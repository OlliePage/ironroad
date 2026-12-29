import IronroadCore

/// What the player has done on the road that can be seen on it.
struct VistaStops: Sendable, Equatable {
    /// A beaten boss is gone for good.
    var bossDefeated = false
    /// The stop at which what they dropped in a lost fight lies.
    var pile: Int?
    /// The last stop on or behind where they are shown. A chest is opened by
    /// whoever gets to it, and not before they are seen to.
    var reached = 0
    /// The short cuts whose gates stand open. Any other is locked.
    var openGates: Set<String> = []

    var gates: [String: WorldGate] { Dictionary(uniqueKeysWithValues: openGates.map { ($0, .open) }) }
}

/// The way through a region that the journey's stops lie on: the main road from
/// the entrance to the boss, measured in one line from its start.
///
/// The journey counts stops, 0 at the entrance. This is the one place that turns
/// a stop into a place in the generated world. Where the road forks it goes by
/// the way the journey took, and by the main road until there is one.
struct VistaRoute: Sendable, Equatable {
    /// A place as the composer asks for it.
    struct Place: Sendable, Equatable {
        let leg: String
        let sMM: Int
        /// The leg after this one, for what can be seen past a fork.
        var onward: String?
    }

    private struct Stretch: Sendable, Equatable {
        let leg: String
        let fromMM: Int
        let lengthMM: Int
    }

    private let stretches: [Stretch]
    /// Each stop's place in the world, the entrance first.
    private let nodes: [WorldRegion.Node]

    /// Nil for a region with no road out of its entrance. `ways` are the ones
    /// taken so far, each by its first stop (`JourneyRegionPayload.Way`).
    init?(region: WorldRegion, by ways: Set<String> = []) {
        let roads = region.legs.filter { $0.kind == "road" }
        let entered = Set(roads.map(\.to))
        guard var node = region.nodes.map(\.id).first(where: { id in
            !entered.contains(id) && roads.contains { $0.from == id }
        }) else { return nil }
        var stretches: [Stretch] = []
        var passed = [node]
        var alongMM = 0
        // A region's roads only ever lead on, but no picture is worth a loop.
        while stretches.count < roads.count {
            let out = roads.filter { $0.from == node }.sorted { $0.ordinal < $1.ordinal }
            let main = out.first { leg in region.nodes.contains { $0.id == leg.to && $0.lane == 0 } }
            guard let leg = out.first(where: { ways.contains($0.to) }) ?? main ?? out.first else { break }
            stretches.append(Stretch(leg: leg.id, fromMM: alongMM, lengthMM: leg.arcMM))
            alongMM += leg.arcMM
            node = leg.to
            passed.append(node)
        }
        self.stretches = stretches
        nodes = passed.compactMap { id in region.nodes.first { $0.id == id } }
    }

    var lengthMM: Int { stretches.last.map { $0.fromMM + $0.lengthMM } ?? 0 }
    var lastStop: Int { stretches.count }

    /// How far along the road a stop is. A stop past the last is the last.
    func alongMM(stop: Int) -> Int {
        guard stop > 0 else { return 0 }
        let stretch = stretches[min(stop, stretches.count) - 1]
        return stretch.fromMM + stretch.lengthMM
    }

    func nearestStop(alongMM along: Int) -> Int {
        (0...lastStop).min { abs(alongMM(stop: $0) - along) < abs(alongMM(stop: $1) - along) } ?? 0
    }

    /// The last stop on or behind a place.
    func reached(alongMM along: Int) -> Int {
        stretches.count(where: { $0.fromMM + $0.lengthMM <= along })
    }

    /// What a stop is called in the world.
    func name(stop: Int) -> String? { nodes.indices.contains(stop) ? nodes[stop].id : nil }

    /// Every stop as the composer asks after it.
    func states(_ stops: VistaStops) -> [WorldNodeState] {
        nodes.enumerated().map { stop, node in
            let isBehind = stop <= stops.reached
            let isSpent = node.kind == "boss" ? stops.bossDefeated : node.kind == "treasure" && isBehind
            return WorldNodeState(
                node: node.id, state: isSpent ? "spent" : isBehind ? "reached" : "revealed", pile: stop == stops.pile)
        }
    }

    /// At a stop, the end of the road that led to it.
    func place(alongMM: Int) -> Place {
        let along = min(max(alongMM, 0), lengthMM)
        let index = stretches.firstIndex { along <= $0.fromMM + $0.lengthMM } ?? stretches.count - 1
        let stretch = stretches[index]
        return Place(
            leg: stretch.leg, sMM: along - stretch.fromMM,
            onward: index + 1 < stretches.count ? stretches[index + 1].leg : nil)
    }
}
