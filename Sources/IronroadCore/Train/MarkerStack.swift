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
    /// In points, for markers of one size.
    public struct Steps: Sendable, Equatable {
        /// How near two markers are when one starts to hide the other.
        public let touching: Double
        /// Off the line, and then for each one further.
        public let first: Double, each: Double

        public init(touching: Double, first: Double, each: Double) {
            self.touching = touching
            self.first = first
            self.each = each
        }

        /// The strip's on iPhone, whose coins are 17 points across.
        public static let strip = Steps(touching: 17, first: 12, each: 6)

        func lift(_ step: Int) -> Double { step == 0 ? 0 : first + each * Double(step - 1) }
    }

    /// The nearest to you stays closest to the line.
    public static func place<ID>(_ markers: [StripMarker<ID>], you: Double, width: Double, by steps: Steps = .strip) -> [PlacedMarker<ID>] {
        // Those past the end all wait there, so they are compared there.
        let places = markers.map { min(max($0.x, 0), width) }
        return stepped(markers.map(\.gap), touching: steps.touching, fromYou: { abs(places[$0] - you) }, apart: { abs(places[$0] - places[$1]) }).map { index, step in
            let lift = steps.lift(step)
            return PlacedMarker(id: markers[index].id, x: places[index], lift: markers[index].gap < 0 ? -lift : lift)
        }
    }

    /// The same on a page, where the line winds and may come back over itself, so near is near in any direction.
    /// `gaps` are you less each of them. They come back in the order they were given in.
    ///
    /// Up is not always onwards here. Where the road runs down the page, a step up for one in front can end behind your
    /// own mark, or right over another's, so it then goes as far as it must to be seen.
    public static func place(_ places: [PagePoint], gaps: [Double], you: PagePoint, by steps: Steps) -> [PagePoint] {
        var placed = places, done: [Int] = []
        for (index, step) in stepped(gaps, touching: steps.touching, fromYou: { places[$0].distance(to: you) }, apart: { places[$0].distance(to: places[$1]) }) {
            let side: Double = gaps[index] < 0 ? -1 : 1, x = places[index].x
            var y = places[index].y + side * steps.lift(step)
            if places[index].distance(to: you) < steps.touching { y = you.y + side * max(side * (y - you.y), 0.7 * steps.first) }
            func isHidden() -> Bool {
                let place = PagePoint(x: x, y: y)
                return step > 0 && place.distance(to: you) < 0.7 * steps.first - 0.01 || done.contains { placed[$0].distance(to: place) < steps.each / 3 }
            }
            while isHidden() { y += side * steps.each }
            placed[index] = PagePoint(x: x, y: y)
            done.append(index)
        }
        return placed
    }

    /// How many steps off the line each stands, the nearest to you first.
    private static func stepped(_ gaps: [Double], touching: Double, fromYou: (Int) -> Double, apart: (Int, Int) -> Double) -> [(index: Int, step: Int)] {
        var taken: [(index: Int, step: Int)] = []
        for index in gaps.indices.sorted(by: { abs(gaps[$0]) < abs(gaps[$1]) }) {
            let step = taken.reduce(fromYou(index) < touching ? 1 : 0) { step, other in
                (gaps[other.index] < 0) == (gaps[index] < 0) && apart(other.index, index) < touching - 3 ? max(step, other.step + 1) : step
            }
            taken.append((index, step))
        }
        return taken
    }
}
