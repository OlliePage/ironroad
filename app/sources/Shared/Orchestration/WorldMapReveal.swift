import Foundation

/// Which of a region's landmarks the player can currently see.
///
/// The route unfolds as the player advances, so a boss is not visible on the
/// first day. The radius is bounded from below rather than above: the player
/// must always be able to see further than one session could carry them, or
/// they would be choosing where to go without being able to see the options.
public enum WorldMapReveal {
    /// Legs revealed ahead of the player. Configurable rather than inlined;
    /// any change must still satisfy
    /// `isSufficient(revealLegs:largestSingleSpend:legCost:)`.
    public static let defaultRevealLegs = 3

    /// Returns passed nodes and the configured number of legs ahead in route
    /// order, and every node up to `furthestLeg`: a knock-out moves the
    /// traveller back and hides nothing they have reached. A short cut counts as
    /// one leg, locked or open, so the player can see where it leads. Invalid
    /// presentation inputs reveal nothing.
    public static func revealedNodes(
        in region: WorldMapRegion,
        atLegIndex legIndex: Int,
        furthestLeg: Int? = nil,
        revealLegs: Int = defaultRevealLegs
    ) -> [WorldMapNode] {
        guard legIndex >= 0, revealLegs >= 0 else { return [] }

        let (candidateHorizon, overflow) = legIndex.addingReportingOverflow(
            revealLegs
        )
        var horizon = overflow ? Int.max : candidateHorizon
        for shortcut in region.shortcuts
        where shortcut.fromLeg >= legIndex && shortcut.fromLeg < horizon && horizon < region.legCount {
            horizon += shortcut.toLeg - shortcut.fromLeg - 1
        }
        horizon = max(horizon, furthestLeg ?? 0)

        return region.nodes
            .filter { $0.legIndex <= horizon }
            .sorted { $0.legIndex < $1.legIndex }
    }

    /// Whether a reveal radius outruns the furthest a single session could
    /// carry the player. A radius that does not is a fake choice, because the
    /// player would be spending into unrevealed ground.
    ///
    /// `legCost` must be the cheapest (minimum) cost among all traversable
    /// legs. Supplying a more expensive leg would understate how many legs the
    /// largest spend can cross and could incorrectly declare the radius safe.
    public static func isSufficient(
        revealLegs: Int,
        largestSingleSpend: Int,
        legCost: Int
    ) -> Bool {
        guard revealLegs >= 0,
              largestSingleSpend >= 0,
              legCost > 0
        else {
            return false
        }

        // Division avoids the overflow risk of multiplying revealLegs by cost.
        return revealLegs > largestSingleSpend / legCost
    }
}
