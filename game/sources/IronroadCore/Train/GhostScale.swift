import Foundation

/// Where a ghost stands on the road. At the ground's true size a phone shows
/// under ten metres, so the distance between you is squeezed: near ones keep
/// their places and far ones close up. A gap is always you minus the ghost.
public enum GhostScale {
    private struct Curve {
        /// From about this many metres on, places close up.
        let closes: Double
        /// The most of the width a gap could ever take.
        let reach: Double
        /// How late and how sharply they begin to.
        let bend: Double

        /// From -1 to 1.
        func place(_ gap: Double) -> Double { gap / pow(pow(abs(gap), bend) + pow(closes, bend), 1 / bend) }
        /// The gap that has this place.
        func gap(_ place: Double) -> Double { closes * place / pow(1 - pow(abs(place), bend), 1 / bend) }
        /// How much of a place one more metre is.
        func slope(_ gap: Double) -> Double { pow(closes, bend) / pow(pow(abs(gap), bend) + pow(closes, bend), 1 + 1 / bend) }
    }

    /// On an iPhone 4.6 points a metre near you, as the boards have it: 9 m is 41 points and 14 m 63.
    private static let page = Curve(closes: 38.2, reach: 0.437, bend: 3)
    /// There is less road on the wrist, so they stand further apart for its width.
    private static let wrist = Curve(closes: 30, reach: 0.62, bend: 1)
    private static func curve(_ width: Double) -> Curve { width < JourneyFrame.widestWrist ? wrist : page }

    /// How much of the width is on the screen at either side of you.
    public static let edge = 0.38

    /// The furthest that one can be and be seen at any width: a little under 48 m.
    public static let farthest = page.gap(edge / page.reach)

    /// Points from you. Less than nothing is behind you, where a ghost is when the gap is plus.
    public static func offset(gap: Double, width: Double) -> Double {
        let curve = curve(width)
        return -curve.reach * width * curve.place(gap)
    }

    /// How far apart two are who stand so many points from each other.
    public static func gap(points: Double, width: Double) -> Double {
        let curve = curve(width)
        return curve.gap(min(max(points / (curve.reach * width), -0.99), 0.99))
    }

    /// The same at any width: a little under 48 m.
    public static func isOnScreen(gap: Double) -> Bool { page.reach * abs(page.place(gap)) <= edge }

    /// A level's stone. It goes with the ghosts for as long as one can be seen,
    /// then straight on, so that it slides in from well past the edge.
    public static func stoneOffset(gap: Double, width: Double) -> Double {
        let last = 48.0, curve = curve(width)
        guard abs(gap) > last else { return offset(gap: gap, width: width) }
        let away = offset(gap: -last, width: width) + curve.reach * width * curve.slope(last) * (abs(gap) - last)
        return gap > 0 ? -away : away
    }

    /// A gap part of the way from one to another, evenly as the eye sees it: a
    /// ghost called back from 300 m would else cross the screen in a blink.
    public static func between(_ from: Double, _ to: Double, part: Double) -> Double {
        let start = page.place(from)
        return page.gap(start + (page.place(to) - start) * min(max(part, 0), 1))
    }
}
