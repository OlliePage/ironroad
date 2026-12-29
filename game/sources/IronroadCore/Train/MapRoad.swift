import Foundation

/// The ground a page shows. It is always 1,000 units across.
public struct MapPage: Equatable, Sendable {
    public let centre: GroundPoint
    public let metresAcross: Double
    /// In units.
    public let height: Double

    static let width = 1_000.0, margin = 120.0
    /// The painted country keeps nearer to its edges, as the approved board does.
    static let paintedMargin = 62.0
    /// What a growing route's page may cover, in metres.
    static let steps: [Double] = [500, 1_000, 2_000, 4_000, 8_000, 16_000, 32_000, 64_000, 128_000]
    /// A new page is no fuller than this, so that the next one is not needed at once.
    static let fullest = 0.6

    /// Units to a metre.
    public var scale: Double { Self.width / metresAcross }

    public func place(_ point: GroundPoint) -> PagePoint {
        PagePoint(x: Self.width / 2 + (point.east - centre.east) * scale, y: height / 2 - (point.north - centre.north) * scale)
    }

    func ground(_ point: PagePoint) -> GroundPoint {
        GroundPoint(east: centre.east + (point.x - Self.width / 2) / scale, north: centre.north - (point.y - height / 2) / scale)
    }

    /// The page that just holds them all inside its margins. It never looks closer than two metres across.
    static func fitting(_ points: [GroundPoint], height: Double, margin: Double) -> MapPage {
        let bounds = Self.bounds(points)
        let across = max((bounds.right - bounds.left) / (width - 2 * margin), (bounds.bottom - bounds.top) / max(1, height - 2 * margin))
        return MapPage(centre: middle(of: bounds), metresAcross: max(2, across * width), height: height)
    }

    /// The page for a route that is still growing: the last one while the road keeps inside its margins, then the smallest step
    /// that has room for more.
    static func growing(_ points: [GroundPoint], height: Double, last: MapPage?) -> MapPage {
        let bounds = Self.bounds(points)
        if let last, last.height == height {
            let first = last.place(GroundPoint(east: bounds.left, north: -bounds.top))
            let second = last.place(GroundPoint(east: bounds.right, north: -bounds.bottom))
            let inner = PageBox(left: margin, top: margin, right: width - margin, bottom: height - margin)
            if inner.holds(first), inner.holds(second) { return last }
        }
        let across = (bounds.right - bounds.left) / (fullest * (width - 2 * margin))
        let down = (bounds.bottom - bounds.top) / (fullest * max(1, height - 2 * margin))
        let needed = max(across, down) * width
        let step = steps.first { $0 >= needed } ?? max(needed, steps[steps.count - 1])
        return MapPage(centre: middle(of: bounds), metresAcross: step, height: height)
    }

    /// With south as down.
    private static func bounds(_ points: [GroundPoint]) -> PageBox { PageBox(points.map { PagePoint(x: $0.east, y: -$0.north) }) }
    private static func middle(of bounds: PageBox) -> GroundPoint { GroundPoint(east: bounds.middle.x, north: -bounds.middle.y) }
}

/// Part of the way on which each step is the first over that ground, or the second.
public struct RoadPiece: Equatable, Sendable {
    public let points: [PagePoint]
    public let metres: [Double]
    /// 1 the first time over this ground, 2 the second.
    public let pass: Int
}

/// The way on the page: a road run over twice is one road.
public struct MapRoad: Equatable, Sendable {
    /// The whole way in order, every four units, a later pass lying on the first.
    public let points: [PagePoint]
    /// Metres covered at each point.
    public let metres: [Double]
    public let passes: [Int]
    /// The road to draw: each stretch once.
    public let lines: [[PagePoint]]

    public static let width = 16.0
    static let half = 8.0, step = 4.0

    public func point(atMetres wanted: Double) -> PagePoint {
        guard let last = points.last, points.count > 1 else { return points.first ?? PagePoint(x: 500, y: 0) }
        var low = 0, high = points.count - 1
        if wanted >= metres[high] { return last }
        while high - low > 1 {
            let middle = (low + high) / 2
            if metres[middle] <= wanted { low = middle } else { high = middle }
        }
        let span = metres[high] - metres[low]
        guard span > 0 else { return points[low] }
        return points[low].towards(points[high], min(1, max(0, (wanted - metres[low]) / span)))
    }

    /// The way from its start as far as this, in stretches of one pass each. The last ends exactly there.
    public func pieces(upTo wanted: Double) -> [RoadPiece] {
        var pieces: [RoadPiece] = []
        var places: [PagePoint] = [], along: [Double] = [], pass = passes.first ?? 1
        func close() {
            if places.count > 1 { pieces.append(RoadPiece(points: places, metres: along, pass: pass)) }
        }
        for index in points.indices where metres[index] <= wanted {
            if passes[index] != pass, let place = places.last, let metre = along.last {
                close()
                (places, along, pass) = ([place], [metre], passes[index])
            }
            places.append(points[index])
            along.append(metres[index])
        }
        if let metre = along.last, let end = metres.last, metre < min(wanted, end) {
            places.append(point(atMetres: wanted))
            along.append(min(wanted, end))
        }
        close()
        return pieces
    }

    // MARK: laying it

    /// The road of a course, and the page it is on. A course with a page of its own keeps it; any other is fitted to one.
    static func lay(_ course: MapCourse, height: Double, on page: MapPage?, margin: Double = MapPage.margin) -> (road: MapRoad, page: MapPage) {
        var page = page ?? MapPage.fitting(course.points, height: height, margin: margin)
        let isFitted = course.isWhole && course.ground == .route
        var way = zip(course.points, course.metres).map { MapStep(place: page.place($0), metres: $1) }
        if way.count > 600 { way = MapGeometry.evenly(way, parts: 599) }
        guard way.count > 1, MapGeometry.length(way.map(\.place)) >= step else {
            let place = way.last ?? MapStep(place: PagePoint(x: MapPage.width / 2, y: height / 2), metres: 0)
            return (MapRoad(points: [place.place], metres: [place.metres], passes: [1], lines: []), page)
        }
        way = withoutKnots(MapGeometry.evenly(steadied(MapGeometry.evenly(way, gap: step)), gap: step))
        // Thinned again to a road's width before the corners are cut, or the cutting would do nothing that can be seen.
        way = cornersCut(cornersCut(MapGeometry.evenly(way, gap: width)))
        if isFitted {
            // Rounding its corners made it a little smaller than its page.
            let ground = way.map { page.ground($0.place) }
            page = MapPage.fitting(ground, height: height, margin: margin)
            way = zip(ground, way).map { MapStep(place: page.place($0), metres: $1.metres) }
        }
        way = MapGeometry.evenly(way, gap: step)
        // Sixteen metres either way is one street, and GPS cannot tell the two sides of it.
        let within = min(60, max(24, 16 * page.scale))
        let joined = MapRoadJoin(points: way.map(\.place), within: within, height: height).joined()
        return (MapRoad(points: joined.points, metres: way.map(\.metres), passes: joined.passes, lines: joined.lines), page)
    }

    /// GPS wanders by a few metres. Averaging over a road's width or so takes that out and rounds the corners.
    private static func steadied(_ way: [MapStep]) -> [MapStep] {
        let reach = 14
        let weights = (0...reach).map { index -> Double in
            let share = Double(index) / (Double(reach) / 2)
            return exp(-(share * share) / 2)
        }
        var steady: [MapStep] = []
        steady.reserveCapacity(way.count)
        for index in way.indices {
            // The same number on each side, so that the ends stay where they are.
            let near = min(reach, index, way.count - 1 - index)
            var total = weights[0], x = way[index].place.x * weights[0], y = way[index].place.y * weights[0]
            if near > 0 {
                for step in 1...near {
                    let before = way[index - step].place, after = way[index + step].place
                    total += 2 * weights[step]
                    x += weights[step] * (before.x + after.x)
                    y += weights[step] * (before.y + after.y)
                }
            }
            steady.append(MapStep(place: PagePoint(x: x / total, y: y / total), metres: way[index].metres))
        }
        return steady
    }

    private static func cornersCut(_ way: [MapStep]) -> [MapStep] {
        guard let first = way.first, let last = way.last else { return way }
        var cut = [first]
        for index in way.indices.dropFirst() {
            cut.append(way[index - 1].towards(way[index], 0.25))
            cut.append(way[index - 1].towards(way[index], 0.75))
        }
        return cut + [last]
    }

    /// A loop too small to see through would be a blot of road, so it is left out. An out-and-back has no inside, and stays.
    private static func withoutKnots(_ way: [MapStep]) -> [MapStep] {
        let height = max(0, way.map(\.place.y).max() ?? 0)
        var seen = MapNear(height: height), kept: [MapStep] = []
        for step in way {
            var first: Int?
            seen.visit(around: step.place, reach: Self.step) { _, index in
                if 9..<30 ~= kept.count - index { first = min(first ?? index, index) }
            }
            if let first, area(kept[first...].map(\.place)) > 150 {
                kept.removeSubrange((first + 1)...)
                seen = MapNear(kept.map(\.place), height: height)
            }
            seen.add(step.place, as: kept.count)
            kept.append(step)
        }
        return kept
    }

    private static func area(_ loop: [PagePoint]) -> Double {
        var twice = 0.0
        for index in loop.indices {
            let a = loop[index], b = loop[(index + 1) % loop.count]
            twice += a.x * b.y - b.x * a.y
        }
        return abs(twice) / 2
    }
}

/// Moves a later pass on to the road that is already there.
private struct MapRoadJoin {
    let points: [PagePoint]
    /// How near another stretch must be to be the same road.
    let within: Double
    let height: Double
    /// Nearer than this many points along the way, and it is only the road's own bend.
    private let bend: Int
    private let easing: Int
    private static let sameRoadFor = 80.0

    init(points: [PagePoint], within: Double, height: Double) {
        self.points = points
        self.within = within
        self.height = height
        bend = max(15, Int((2.5 * within / MapRoad.step).rounded(.up)))
        easing = max(9, Int((within * 0.375).rounded()))
    }

    func joined() -> (points: [PagePoint], passes: [Int], lines: [[PagePoint]]) {
        var first = MapNear(height: height)
        var kept: [PagePoint] = [], passes: [Int] = []
        /// For each point of road drawn once, how often it has been gone over and when that last was.
        var over: [Int: (times: Int, last: Int)] = [:]
        /// The drawn point that each later point lies on.
        var follows: [Int?] = []

        func nearest(to index: Int) -> Int? {
            var best: (gap: Double, name: Int)?
            first.visit(around: points[index], reach: within) { gap, name in
                guard index - name > bend else { return }
                if let known = best, (known.gap, known.name) <= (gap, name) { return }
                best = (gap, name)
            }
            return best?.name
        }

        var index = 0
        while index < points.count {
            let run = laterPass(from: index, nearest)
            guard Double(run.count) * MapRoad.step >= Self.sameRoadFor else {
                kept.append(points[index])
                passes.append(1)
                follows.append(nil)
                first.add(points[index], as: index)
                index += 1
                continue
            }
            for (offset, name) in run.enumerated() {
                let at = index + offset
                var ease = at == 0 ? 1 : min(1, Double(offset + 1) / Double(easing))
                if index + run.count < points.count { ease = min(ease, Double(run.count - offset) / Double(easing)) }
                kept.append(points[at].towards(points[name], ease))
                let isOff = kept[at].distance(to: points[name]) > 3
                var (times, last) = (1, -bend)
                for near in (name - 2)...(name + 2) {
                    if let known = over[near], (known.times, known.last) > (times, last) { (times, last) = known }
                }
                if at - last > bend { times += 1 }
                over[name] = (times, at)
                passes.append(isOff ? 1 : times)
                follows.append(isOff ? nil : name)
            }
            index += run.count
        }
        markTurns(kept, follows, &passes)
        return (gliding(kept), passes, lines(kept, passes))
    }

    /// The points of road drawn before that the way lies on from here, for as long as it does. A few steps off it do not count.
    private func laterPass(from start: Int, _ nearest: (Int) -> Int?) -> [Int] {
        var run: [Int] = [], missed = 0, index = start, last: Int?
        while index < points.count, missed < 5 {
            if let name = nearest(index) {
                run += Array(repeating: last ?? name, count: missed) + [name]
                (last, missed) = (name, 0)
            } else {
                missed += 1
            }
            index += 1
        }
        return run
    }

    /// Coming back from a turn, the first few points lie on the road but were too near the turn to be told apart.
    private func markTurns(_ kept: [PagePoint], _ follows: [Int?], _ passes: inout [Int]) {
        for index in kept.indices.dropFirst() where follows[index] != nil && follows[index - 1] == nil {
            var back = index - 1
            while back > 1, passes[back] == 1 {
                var least = (gap: Double.infinity, name: 0)
                for name in max(0, back - 2 * bend)..<(back - 1) {
                    let gap = kept[back].distance(to: kept[name])
                    if gap < least.gap { least = (gap, name) }
                }
                if least.gap > 3 || back - least.name < 3 { break }
                passes[back] = 2
                back -= 1
            }
        }
    }

    private func lines(_ kept: [PagePoint], _ passes: [Int]) -> [[PagePoint]] {
        var lines: [[PagePoint]] = [], line: [PagePoint] = []
        for (index, point) in kept.enumerated() {
            if passes[index] == 1 {
                if line.isEmpty, index > 0 { line.append(kept[index - 1]) }
                line.append(point)
            } else if !line.isEmpty {
                lines.append(line + [point])
                line = []
            }
        }
        if !line.isEmpty { lines.append(line) }
        // Rounding the corners can leave a run that came home a step short of its own start.
        if kept.count > bend {
            closeGap(kept, from: 0, to: bend..<kept.count, &lines)
            closeGap(kept, from: kept.count - 1, to: 0..<(kept.count - bend), &lines)
        }
        return lines.filter { $0.count > 1 }
    }

    private func closeGap(_ kept: [PagePoint], from end: Int, to others: Range<Int>, _ lines: inout [[PagePoint]]) {
        var least = Double.infinity, nearest = end
        for other in others {
            let gap = kept[end].distance(to: kept[other])
            if gap < least { (least, nearest) = (gap, other) }
        }
        if MapRoad.step < least, least < within + MapRoad.half { lines.append([kept[end], kept[nearest]]) }
    }

    /// Where a later lap joins the first, its place jumped along the road. The jump is spread over the steps on each side of
    /// it, so that a mark on the way glides.
    private func gliding(_ kept: [PagePoint]) -> [PagePoint] {
        var kept = kept
        let reach = 10
        var index = 1
        while index < kept.count {
            if kept[index - 1].distance(to: kept[index]) > 2.5 * MapRoad.step {
                let from = max(0, index - 1 - reach), to = min(kept.count - 1, index + reach)
                let steps = kept[from...to].map { MapStep(place: $0, metres: 0) }
                kept.replaceSubrange(from...to, with: MapGeometry.evenly(steps, parts: steps.count - 1).map(\.place))
                index = to
            }
            index += 1
        }
        return kept
    }
}
