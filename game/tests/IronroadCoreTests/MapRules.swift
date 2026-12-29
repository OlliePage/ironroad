import Foundation
@testable import IronroadCore

/// The twenty made-up runs of the approved proof. All are sums; none is a real place.
enum MapRoutes {
    static let names = ["ring", "long thin loop", "out and back", "figure of eight", "12 laps of a track", "1 km stub", "straight 5 km canal",
                        "canal with one bend", "city blocks", "hairpins up a hill", "spiral", "lollipop", "star of five spurs", "coast path",
                        "two parks and a street", "square of 200 m", "crosses itself six times", "ring with GPS noise", "stub with GPS noise",
                        "city blocks and a tunnel"]

    private static let all: [String: [Double]] = {
        let tests = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let file = tests.appending(path: "Fixtures/train-map/demo-routes.json")
        guard let data = try? Data(contentsOf: file) else { return [:] }
        return (try? JSONDecoder().decode([String: [Double]].self, from: data)) ?? [:]
    }()

    /// The run as the iPhone would have it, at three metres a second.
    static func fixes(_ name: String, share: Double = 1) -> [RouteFix] {
        let numbers = all[name] ?? []
        let points = stride(from: 0, to: numbers.count - 1, by: 2).map { (numbers[$0], numbers[$0 + 1]) }
        return fixes(Array(points.prefix(max(1, Int(Double(points.count) * share)))))
    }

    static func fixes(_ points: [(Double, Double)], speed: Double = 3) -> [RouteFix] {
        var fixes: [RouteFix] = [], at = Date(timeIntervalSince1970: 1_800_000_000)
        for (east, north) in points {
            if let last = fixes.last { at += max(1, hypot(east - last.east, north - last.north) / speed) }
            fixes.append(RouteFix(at: at, east: east, north: north, accuracy: 5, speed: speed))
        }
        return fixes
    }

    static func length(_ fixes: [RouteFix]) -> Double { zip(fixes, fixes.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) } }

    static func course(_ fixes: [RouteFix], isWhole: Bool = true) -> MapCourse? {
        MapCourse.route(fixes, runMetres: length(fixes), activity: .running, isWhole: isWhole)
    }
}

/// The rules a map keeps, looked at from outside. Each breach is told in words.
struct MapRules {
    let map: InkedMapLayout
    private let drawn: [PagePoint]
    private let near: MapNear

    static func breaches(_ map: InkedMapLayout) -> [String] {
        let rules = MapRules(map)
        return [rules.mountains, rules.trees, rules.lowThings, rules.water, rules.levels].flatMap { $0 }
    }

    /// The corners of squares with nothing in them.
    static func blanks(_ map: InkedMapLayout) -> [PagePoint] {
        var land = MapLand(way: map.way, roads: nil, height: map.page.height, seed: 1, tip: nil)
        land.country = map.country
        return land.emptySquares()
    }

    private init(_ map: InkedMapLayout) {
        self.map = map
        drawn = map.roads.flatMap { MapGeometry.evenly($0, gap: MapRoad.step) }
        near = MapNear(drawn, height: map.page.height)
    }

    /// Between a shape and the edge of the road. Less than nothing if the road runs through it.
    private func gap(_ shape: [PagePoint]) -> Double {
        var isCrossed = false
        near.visit(PageBox(shape)) { point, _ in
            isCrossed = MapGeometry.isInside(point, shape)
            return !isCrossed
        }
        if isCrossed { return -MapRoad.half }
        let nearest = MapGeometry.edge(shape, gap: 6).map { near.distance($0, reach: 60) }.min() ?? .infinity
        return nearest - MapRoad.half
    }

    private func told(_ piece: SceneryPiece) -> String {
        "\(MapDrawing.all[piece.drawing].name) at \(Int(piece.foot.x)), \(Int(piece.foot.y))"
    }

    private var mountains: [String] {
        var found: [String] = []
        for rock in map.country.mountains + map.country.peaks.map(\.rock) {
            let shape = rock.outline
            if gap(shape) < MapLand.mountainClear - 0.5 { found.append("\(told(rock)) is too near the road") }
            let isWet = map.country.water.contains { water in
                water.holds(shape[0]) || water.shape.contains { MapGeometry.isInside($0, shape) }
            }
            if isWet { found.append("\(told(rock)) stands in water") }
        }
        return found
    }

    private var trees: [String] {
        var found: [String] = []
        for tree in map.country.trees {
            let shape = tree.outline
            let foot = tree.roots.map { near.distance($0, reach: 60) }.min() ?? .infinity
            if foot - MapRoad.half < MapLand.treeClear - 0.5 { found.append("\(told(tree)) has its foot too near the road") }
            var hidden = 0.0
            near.visit(PageBox(shape)) { point, _ in
                if MapGeometry.isInside(point, shape) { hidden += MapRoad.step }
                return true
            }
            if hidden > MapLand.mostHidden { found.append("\(told(tree)) hides \(Int(hidden)) units of road") }
        }
        return found
    }

    private var lowThings: [String] {
        let low = map.country.rocks + map.country.islands + map.country.reeds + map.country.heather
        return low.filter { gap($0.outline) < 0 }.map { "\(told($0)) lies on the road" }
    }

    private var water: [String] {
        let country = map.country
        var found: [String] = []
        for bridge in country.bridges {
            if bridge.start.distance(to: bridge.end) > MapBridge.longest { found.append("a bridge is too long") }
            if max(near.distance(bridge.start, reach: 60), near.distance(bridge.end, reach: 60)) > 6 { found.append("a bridge is off the road") }
        }
        let wet = drawn.first { point in
            let isWet = country.water.contains { $0.holds(point, gap: MapRoad.half) }
            return isWet && !country.bridges.contains { point.distance(from: $0.start, to: $0.end) < 5 }
        }
        if let wet { found.append("water meets the road with no bridge at \(Int(wet.x)), \(Int(wet.y))") }
        return found
    }

    private var levels: [String] {
        let peaks = map.country.peaks, page = PageBox(left: 0, top: 0, right: MapPage.width, bottom: map.page.height)
        var found: [String] = []
        for (index, peak) in peaks.enumerated() {
            if near.hasAny(in: peak.name) { found.append("the name of \(peak.id) lies on the road") }
            let top = PagePoint(x: peak.name.left, y: peak.rock.summit.y - StandingPeak.flag)
            if !page.holds(top) || !page.holds(PagePoint(x: peak.name.right, y: peak.name.bottom)) { found.append("\(peak.id) is off the page") }
            for other in peaks.dropFirst(index + 1) where !peak.name.isApart(from: other.name) {
                found.append("the names of \(peak.id) and \(other.id) overlap")
            }
        }
        return found
    }
}
