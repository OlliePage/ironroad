import Foundation

/// Where a region's places, roads and names lie on the page of its chart, which is 1,000 units across like a run's map. The
/// places are where the region says they are. The roads between them wind, and are laid before any scenery.
public struct RouteChartPage: Equatable, Sendable {
    public let height: Double
    public let spots: [String: PagePoint]
    /// By leg, from its start to its end, with a point every four units.
    public let lines: [String: [PagePoint]]
    /// The road that comes in from the foot of the page to the entrance.
    public let entry: [PagePoint]
    /// Room for the name of each place, and for what each short cut asks, by the id of either. One there was no room for has none.
    public let names: [String: PageBox]
    /// Where on each short cut its lock hangs.
    public let locks: [String: PagePoint]

    /// How much of the page a mark covers, from its middle.
    static let mark = 32.0
    static let nameHeight = 48.0
    /// From one line of a gate's words to the next.
    public static let lineHeight = 42.0

    /// The least distance between two places, so that marks can be drawn small enough to stay apart.
    public var closest: Double {
        let all = Array(spots.values)
        var least = Double.infinity
        for index in all.indices { for other in all[..<index] { least = min(least, other.distance(to: all[index])) } }
        return least
    }

    /// The same page for the same region, whoever looks at it and whenever.
    public static func laid(_ graph: RouteGraph) -> RouteChartPage {
        let scale = MapPage.width / max(1, graph.width)
        var spots: [String: PagePoint] = [:]
        for place in graph.places { spots[place.id] = PagePoint(x: place.spot.x * scale, y: place.spot.y * scale) }
        var pen = RouteChartPen(graph: graph, spots: spots, height: graph.height * scale)
        pen.layRoads()
        pen.layShortcuts()
        let room = names(graph, spots: spots, lines: pen.entry + pen.lines.values.joined(), height: pen.height, shortcuts: pen.lines)
        return RouteChartPage(height: pen.height, spots: spots, lines: pen.lines, entry: pen.entry, names: room.names, locks: room.locks)
    }

    /// Beside its place, on whichever side leaves the roads, the marks and the other names clear.
    private static func names(_ graph: RouteGraph, spots: [String: PagePoint], lines: [PagePoint], height: Double,
                              shortcuts: [String: [PagePoint]]) -> (names: [String: PageBox], locks: [String: PagePoint]) {
        let near = MapNear(lines, height: height)
        var taken: [String: PageBox] = [:], locks: [String: PagePoint] = [:]
        @discardableResult
        func put(_ id: String, _ lines: [String], beside spot: PagePoint, first side: Double, gaps: [Double]) -> Bool {
            // The game's font at 40 units is seldom wider than this. The screen sets a longer line smaller.
            let wide = Double(17 * (lines.map(\.count).max() ?? 0) + 14), half = (nameHeight + lineHeight * Double(lines.count - 1)) / 2
            for side in [side, -side] {
                for gap in gaps {
                    let left = side > 0 ? spot.x + gap : spot.x - gap - wide
                    let box = PageBox(left: left, top: spot.y - half, right: left + wide, bottom: spot.y + half)
                    let marks = spots.contains { $0.key != id && !box.isApart(from: PageBox(round: $0.value, by: mark)) }
                    if left < 20 || box.right > MapPage.width - 20 || marks || near.hasAny(in: box.grown(by: MapRoad.half + 2)) { continue }
                    if taken.values.contains(where: { !box.isApart(from: $0, by: 6) }) { continue }
                    taken[id] = box
                    return true
                }
            }
            return false
        }
        for place in graph.places.sorted(by: { ($0.depth, $0.lane) < ($1.depth, $1.lane) }) {
            guard let spot = spots[place.id] else { continue }
            let side = place.lane != 0 ? Double(place.lane) : place.depth.isMultiple(of: 2) ? -1 : 1
            put(place.id, [place.name], beside: spot, first: side, gaps: [40, 58, 76, 100])
        }
        for leg in graph.legs {
            guard let gate = leg.gate, let line = shortcuts[leg.id], let foot = line.first, line.count > 8 else { continue }
            // As near its lower end as there is room for the words beside it, but off the road that both leave from.
            let along = [0.25, 0.35, 0.45, 0.55, 0.65, 0.75].map { line[Int(Double(line.count) * $0)] }
            locks[leg.id] = along.first { spot in
                put(leg.id, gate.lines, beside: spot, first: spot.x < foot.x ? -1 : 1, gaps: [24, 34, 50])
            } ?? along[0]
        }
        return (taken, locks)
    }
}

/// Lays the lines of a page. Every bend is thrown from the region's own dice.
private struct RouteChartPen {
    let graph: RouteGraph
    let spots: [String: PagePoint]
    let height: Double
    var lines: [String: [PagePoint]] = [:]
    var entry: [PagePoint] = []
    private var dice: MapDice
    /// The side each short cut goes round by: 1 is the right.
    private var rounds: [String: Double] = [:]

    init(graph: RouteGraph, spots: [String: PagePoint], height: Double) {
        (self.graph, self.spots, self.height) = (graph, spots, height)
        dice = MapDice(seed: FNV1a64.hash(graph.id.utf8), for: "route-chart")
        for leg in graph.legs where leg.gate != nil { rounds[leg.id] = dice.isHeads() ? 1 : -1 }
    }

    /// The main road from end to end, then each branch from its fork to where it joins again.
    mutating func layRoads() {
        let roads = graph.legs.filter { $0.gate == nil }
        var placed: Set<String> = []
        for first in roads where lines[first.id] == nil {
            var path = [first]
            while let end = path.last?.to, !placed.contains(end), path.count < roads.count, let next = roads.first(where: { $0.from == end }) {
                path.append(next)
            }
            lay(path, isMain: placed.isEmpty)
            placed.formUnion([first.from] + path.map(\.to))
        }
    }

    private mutating func lay(_ path: [RouteGraph.Leg], isMain: Bool) {
        guard let start = path.first.flatMap({ spots[$0.from] }) else { return }
        var points = [start], side = dice.isHeads() ? 1.0 : -1
        for leg in path {
            guard let from = spots[leg.from], let to = spots[leg.to] else { return }
            let middle = from.towards(to, 0.5)
            let swing: Double
            if !isMain {
                side = to.x == from.x ? side : middle.x < MapPage.width / 2 ? -1 : 1
                swing = dice.between(12, 26)
            } else if let other = company(of: leg) {
                // Away from whatever runs beside it, or the two would run into one.
                side = -other
                swing = dice.between(16, 34)
            } else {
                side = -side
                swing = dice.between(34, 78)
            }
            points += [PagePoint(x: middle.x + side * swing, y: middle.y), to]
        }
        // The road goes on through each end of a branch, and off the page below the entrance.
        let into = graph.legs.first { $0.to == path[0].from && $0.gate == nil }.flatMap { spots[$0.from] }
        let below = PagePoint(x: start.x - 26, y: max(start.y + 40, height + 24))
        let on = graph.legs.first { $0.from == path[path.count - 1].to && $0.gate == nil }.flatMap { spots[$0.to] }
        let end = points[points.count - 1]
        let through = [into ?? below] + points + [on ?? PagePoint(x: end.x, y: end.y - 60)]
        for (index, leg) in path.enumerated() {
            let at = 2 * index
            let half = Self.curve(through, at), other = Self.curve(through, at + 1)
            lines[leg.id] = MapGeometry.evenly(half + other.dropFirst(), gap: MapRoad.step)
        }
        if isMain {
            entry = MapGeometry.evenly(Self.curve([PagePoint(x: below.x - 14, y: below.y + 100), below] + points, 0), gap: MapRoad.step)
        }
    }

    /// The side on which a branch or a short cut runs beside this leg of the main road: 1 is the right.
    private func company(of leg: RouteGraph.Leg) -> Double? {
        guard let from = graph.place(leg.from)?.depth, let to = graph.place(leg.to)?.depth, from < to else { return nil }
        if let branch = graph.places.first(where: { $0.lane != 0 && (from...to).contains($0.depth) }) { return Double(branch.lane) }
        for round in graph.legs {
            guard let side = rounds[round.id], let start = graph.place(round.from)?.depth, let end = graph.place(round.to)?.depth else { continue }
            if start <= from, to <= end { return side }
        }
        return nil
    }

    /// Out to one side, and back in at its end.
    mutating func layShortcuts() {
        for leg in graph.legs where leg.gate != nil {
            guard let from = spots[leg.from], let to = spots[leg.to] else { continue }
            let out = (rounds[leg.id] ?? 1) * dice.between(112, 140)
            let bow = [PagePoint(x: from.x - out, y: from.y), from, PagePoint(x: from.x + out, y: from.y + 0.3 * (to.y - from.y)),
                       PagePoint(x: to.x + out, y: to.y - 0.3 * (to.y - from.y)), to, PagePoint(x: to.x - out, y: to.y)]
            let line = (0..<3).flatMap { Self.curve(bow, $0).dropLast() } + [to]
            lines[leg.id] = MapGeometry.evenly(line, gap: MapRoad.step)
        }
    }

    /// The smooth line from the point after this one to the next, that goes through all four round it.
    private static func curve(_ points: [PagePoint], _ index: Int) -> [PagePoint] {
        let before = points[index], a = points[index + 1], b = points[index + 2], after = points[index + 3], parts = 24
        func through(_ p: Double, _ q: Double, _ r: Double, _ s: Double, _ t: Double) -> Double {
            0.5 * (2 * q + (r - p) * t + (2 * p - 5 * q + 4 * r - s) * t * t + (3 * q - p - 3 * r + s) * t * t * t)
        }
        return (0...parts).map { part in
            let t = Double(part) / Double(parts)
            return PagePoint(x: through(before.x, a.x, b.x, after.x, t), y: through(before.y, a.y, b.y, after.y, t))
        }
    }
}

private extension PageBox {
    init(round point: PagePoint, by reach: Double) {
        self.init(left: point.x - reach, top: point.y - reach, right: point.x + reach, bottom: point.y + reach)
    }
}

// MARK: - The Lowlands

extension RouteChartPage {
    /// The painted chart of the first region has its road already, so here it is followed: measured from the picture, whose size
    /// on the page is 1,000 by 1,333. The stops stand on it: the gate, the tents, the bridge and the castle where they are
    /// painted, and the others spread between.
    public static func painted(_ graph: RouteGraph) -> RouteChartPage {
        let road = stride(from: 0, to: paintedRoad.count - 1, by: 2).map { PagePoint(x: paintedRoad[$0], y: paintedRoad[$0 + 1]) }
        let places = graph.places.sorted { $0.depth < $1.depth }
        var spots: [String: PagePoint] = [:], lines: [String: [PagePoint]] = [:]
        for (place, at) in zip(places, paintedStops) { spots[place.id] = road[at] }
        for leg in graph.legs {
            guard let from = places.firstIndex(where: { $0.id == leg.from }), from + 1 < paintedStops.count else { continue }
            lines[leg.id] = MapGeometry.evenly(Array(road[paintedStops[from]...paintedStops[from + 1]]), gap: MapRoad.step)
        }
        return RouteChartPage(height: 1_448.0 / 1_086 * MapPage.width, spots: spots, lines: lines,
                              entry: MapGeometry.evenly(Array(road[...paintedStops[0]]), gap: MapRoad.step),
                              names: names(graph, spots: spots, lines: road, height: 1_334, shortcuts: [:]).names, locks: [:])
    }

    private static let paintedStops = [5, 12, 27, 39, 48, 53, 58, 63, 68, 74, 82, 88]
    private static let paintedRoad: [Double] = [
        509, 1300, 506, 1280, 491, 1262, 487, 1240, 485, 1222, 484, 1200, 483, 1180, 477, 1163, 474, 1146, 479, 1130, 488, 1119,
        499, 1106, 503, 1092, 501, 1078, 492, 1064, 483, 1050, 478, 1038, 472, 1023, 469, 1005, 473, 989, 482, 974, 492, 961,
        499, 945, 500, 930, 498, 915, 491, 900, 485, 885, 476, 871, 461, 860, 452, 850, 448, 838, 453, 825, 466, 815, 483, 809,
        496, 800, 505, 789, 520, 783, 538, 778, 548, 768, 552, 755, 552, 741, 547, 728, 537, 715, 527, 703, 518, 692, 513, 679,
        511, 665, 512, 650, 514, 638, 520, 625, 528, 611, 532, 597, 532, 583, 529, 567, 524, 555, 515, 540, 503, 525, 491, 512,
        477, 500, 467, 488, 462, 475, 460, 460, 463, 445, 471, 430, 481, 418, 492, 408, 503, 398, 513, 385, 516, 370, 521, 356,
        523, 342, 518, 330, 508, 320, 494, 312, 478, 302, 466, 290, 462, 278, 468, 267, 486, 260, 506, 252, 520, 244, 528, 234,
        527, 224, 517, 214, 505, 206, 505, 195, 511, 184, 518, 172, 522, 160,
    ]
}
