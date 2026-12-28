import Foundation

/// Where a ghost stands on the road. At the ground's true size a phone shows
/// under ten metres, so the distance between you is squeezed: near ones keep
/// their places and far ones close up. A gap is always you minus the ghost.
public enum GhostScale {
    /// The metres at which a gap has used half its reach.
    public static let halfway = 30.0
    /// The most of the width a gap could ever take, and how much of it is on the screen.
    public static let reach = 0.62, edge = 0.38

    /// Points from you. Less than nothing is behind you, where a ghost is when the gap is plus.
    public static func offset(gap: Double, width: Double) -> Double {
        -reach * width * squeezed(gap)
    }

    /// The same at any width: a little under 48 m.
    public static func isOnScreen(gap: Double) -> Bool { reach * abs(squeezed(gap)) <= edge }

    /// A level's stone. It goes with the ghosts for as long as one can be seen,
    /// then straight on, so that it slides in from well past the edge.
    public static func stoneOffset(gap: Double, width: Double) -> Double {
        let last = 48.0
        guard abs(gap) > last else { return offset(gap: gap, width: width) }
        let slope = reach * width * halfway / ((last + halfway) * (last + halfway))
        let away = offset(gap: -last, width: width) + slope * (abs(gap) - last)
        return gap > 0 ? -away : away
    }

    /// A gap part of the way from one to another, evenly as the eye sees it: a
    /// ghost called back from 300 m would else cross the screen in a blink.
    public static func between(_ from: Double, _ to: Double, part: Double) -> Double {
        let place = squeezed(from) + (squeezed(to) - squeezed(from)) * min(max(part, 0), 1)
        return halfway * place / (1 - abs(place))
    }

    private static func squeezed(_ gap: Double) -> Double { gap / (abs(gap) + halfway) }
}
