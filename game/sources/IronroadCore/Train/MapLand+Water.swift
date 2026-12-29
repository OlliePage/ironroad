import Foundation

/// The lake, the rivers that feed it and leave it, and the islands.
extension MapLand {
    mutating func placeWater() {
        var dice = MapDice(seed: seed, for: "lake")
        if paintedLake == nil {
            for _ in 0..<6 {
                guard let shore = lake(&dice, isSmall: false) else { continue }
                country.water.append(.lake(shore))
                break
            }
        }
        let middle = country.water.first.map { lake -> PagePoint in
            let count = Double(lake.shape.count)
            return PagePoint(x: lake.shape.reduce(0) { $0 + $1.x } / count, y: lake.shape.reduce(0) { $0 + $1.y } / count)
        }
        placeRivers(from: middle)
        var second = MapDice(seed: seed, for: "tarn")
        if middle != nil, second.throwOne() < 0.75, let shore = lake(&second, isSmall: true) { country.water.append(.lake(shore)) }
        knowShores()
    }

    mutating func knowShores() {
        shore = MapNear(height: height)
        for water in country.water {
            let points = water.kind == .lake ? MapGeometry.edge(water.shape, gap: 12) : water.shape
            for point in points { shore.add(point, as: 0) }
        }
    }

    private func lake(_ dice: inout MapDice, isSmall: Bool) -> [PagePoint]? {
        var best: (worth: Double, place: PagePoint)?
        let least = isSmall ? 62.0 : 74, fromTip = isSmall ? 260.0 : 330
        for x in stride(from: 80.0, to: 940, by: 30) {
            for y in stride(from: 190.0, to: height - 60, by: 30) {
                let place = PagePoint(x: x, y: y), luck = dice.throwOne(), room = min(190, road.distance(place, reach: 190))
                if room < least || isOnPeak(PageBox(left: x - 40, top: y - 30, right: x + 40, bottom: y + 30)) { continue }
                if let tip, tip.distance(to: place) < fromTip { continue }
                if isInWater(place, gap: 110) { continue }
                let worth = room + 90 * luck - 0.12 * abs(y - 0.62 * height)
                if worth > best?.worth ?? -.infinity { best = (worth, place) }
            }
        }
        let wide = isSmall ? dice.between(80, 120) : dice.between(170, 250)
        let tall = isSmall ? dice.between(34, 50) : dice.between(78, 112)
        let lean = (0..<4).map { _ in dice.between(0, 2 * .pi) }
        guard let place = best?.place else { return nil }
        let shore = shoreline(round: place, wide: wide, tall: tall, lean: lean), box = PageBox(shore)
        return box.width < (isSmall ? 90 : 120) || box.height < (isSmall ? 34 : 56) ? nil : shore
    }

    /// A shore that wanders, and stops short of the road and of a level's mountain.
    func shoreline(round middle: PagePoint, wide: Double, tall: Double, lean: [Double]) -> [PagePoint] {
        let turns = 64, clear = MapRoad.half + 24
        func toward(_ turn: Int, _ far: Double) -> PagePoint {
            let angle = 2 * Double.pi * Double(turn) / Double(turns)
            return PagePoint(x: middle.x + far * cos(angle), y: middle.y + far * sin(angle))
        }
        var reach: [Double] = []
        for turn in 0..<turns {
            let angle = 2 * Double.pi * Double(turn) / Double(turns)
            var bays = 1 + 0.17 * sin(2 * angle + lean[0])
            bays += 0.11 * sin(3 * angle + lean[1])
            bays += 0.07 * sin(5 * angle + lean[2])
            bays += 0.04 * sin(9 * angle + lean[3])
            let across = cos(angle) / wide, down = sin(angle) / tall
            let full = bays / (across * across + down * down).squareRoot()
            var far = 12.0
            while far < full {
                let next = toward(turn, far + 6)
                if firm.distance(next, reach: clear) < clear { break }
                if isOnPeak(PageBox(left: next.x, top: next.y, right: next.x, bottom: next.y), gap: 10) { break }
                far += 6
            }
            reach.append(min(far, full))
        }
        // No spikes of water between two bends of the road.
        for _ in 0..<3 {
            reach = reach.indices.map { turn in
                let sides = reach[(turn + turns - 1) % turns] + reach[turn] + reach[(turn + 1) % turns]
                return min(reach[turn], sides / 3 + 2)
            }
        }
        return reach.indices.map { toward($0, reach[$0]) }
    }

    mutating func placeIslands() {
        var dice = MapDice(seed: seed, for: "islands")
        for lake in country.water where lake.kind == .lake {
            let box = PageBox(lake.shape)
            for (name, least) in [("wood-isle", 330.0), ("rock-isle", 190.0), ("tree-isle", 170.0), ("skerry", 120.0)] where box.width >= least {
                guard let drawing = MapDrawing.places(named: [name]).first else { continue }
                for _ in 0..<30 {
                    let x = dice.between(box.left, box.right), y = dice.between(box.top, box.bottom)
                    if putIsland(SceneryPiece(drawing, x: x, y: y, width: MapDrawing.all[drawing].drawn * 1.3), in: lake) { break }
                }
            }
        }
    }

    private mutating func putIsland(_ piece: SceneryPiece, in lake: MapWater) -> Bool {
        for side in [-0.75, 0, 0.75] {
            for up in [-12.0, 8, 26] {
                let point = PagePoint(x: piece.foot.x + side * piece.width, y: piece.foot.y - up)
                if !MapGeometry.isInside(point, lake.shape) { return false }
            }
        }
        let shape = piece.outline, box = PageBox(shape)
        guard isClearOfRoad(shape, by: 4), !isOnPeak(box), rockBoxes.allSatisfy({ box.isApart(from: $0, by: 22) }) else { return false }
        country.islands.append(piece)
        rockBoxes.append(box)
        return true
    }
}

// MARK: rivers

/// The cells of ten units that a river finds its way through.
private struct RiverGround {
    static let size = 10.0, off = 5
    let columns = 111
    let rows: Int
    /// What it costs water to go through each cell. Infinite where it may not go.
    var cost: [Double]

    init(height: Double) {
        rows = Int(height / Self.size) + 11
        cost = Array(repeating: .infinity, count: columns * rows)
    }

    func cell(_ column: Int, _ row: Int) -> Int? {
        let (column, row) = (column + Self.off, row + Self.off)
        return 0..<columns ~= column && 0..<rows ~= row ? column * rows + row : nil
    }

    func column(_ cell: Int) -> Int { cell / rows - Self.off }
    func row(_ cell: Int) -> Int { cell % rows - Self.off }
    func place(_ cell: Int) -> PagePoint { PagePoint(x: Double(column(cell)) * Self.size, y: Double(row(cell)) * Self.size) }
    var firstRow: Int { -Self.off }
    var lastRow: Int { rows - 1 - Self.off }
    var firstColumn: Int { -Self.off }
    var lastColumn: Int { columns - 1 - Self.off }
}

/// A place where a river may go under the road: straight across it, where the road itself is straight.
private struct RiverCrossing {
    let place: PagePoint
    /// One unit across the road.
    let across: PagePoint
    let to: Int
}

private struct RiverPaths {
    var best: [Double]
    var from: [Int]
    var under: [Int: RiverCrossing] = [:]
}

/// The cheapest waiting cell first.
private struct RiverQueue {
    private var heap: [(cost: Double, cell: Int)] = []

    mutating func add(_ cost: Double, _ cell: Int) {
        heap.append((cost, cell))
        var child = heap.count - 1
        while child > 0, heap[child] < heap[(child - 1) / 2] {
            heap.swapAt(child, (child - 1) / 2)
            child = (child - 1) / 2
        }
    }

    mutating func next() -> (cost: Double, cell: Int)? {
        guard let first = heap.first, let last = heap.popLast() else { return nil }
        guard !heap.isEmpty else { return first }
        heap[0] = last
        var parent = 0
        while true {
            var least = parent
            for child in [2 * parent + 1, 2 * parent + 2] where child < heap.count && heap[child] < heap[least] { least = child }
            if least == parent { return first }
            heap.swapAt(parent, least)
            parent = least
        }
    }
}

extension MapLand {
    /// Finds the way water would take to the edge of the page. It may meet the road only at right angles, and there it is
    /// given a bridge.
    private mutating func placeRivers(from lake: PagePoint?) {
        var dice = MapDice(seed: seed, for: "rivers")
        let bends = MapHills(&dice, size: 55), clear = MapRoad.half + 26
        var ground = RiverGround(height: height)
        for cell in ground.cost.indices {
            let place = ground.place(cell), luck = dice.throwOne()
            if firm.distance(place, reach: clear) < clear { continue }
            if isOnPeak(PageBox(left: place.x, top: place.y, right: place.x, bottom: place.y), gap: 14) { continue }
            let bend = bends(place.x, place.y)
            ground.cost[cell] = 1 + 5 * bend * bend + 0.8 * luck
        }
        let fords = crossings(on: ground)
        let left = ground.firstColumn, right = ground.lastColumn, rows = ground.firstRow...ground.lastRow
        func edge(_ columns: ClosedRange<Int>, _ rows: ClosedRange<Int>) -> [Int] {
            columns.flatMap { column in rows.compactMap { ground.cell(column, $0) } }
        }
        let bottom = edge(left...right, ground.lastRow...ground.lastRow), top = edge(left...right, ground.firstRow...ground.firstRow)
        let sides = edge(left...left, rows) + edge(right...right, rows)

        guard let lake else {
            for _ in 0..<4 {
                guard let start = ground.cell(5 + dice.below(90), ground.firstRow), ground.cost[start].isFinite else { continue }
                if layRiver(on: ground, flow(from: start, on: ground, fords), to: bottom, from: 10, to: 26) { return }
            }
            return
        }
        let row = Int((lake.y / RiverGround.size).rounded())
        guard let start = ground.cell(Int((lake.x / RiverGround.size).rounded()), row) else { return }
        var paths = flow(from: start, on: ground, fords)
        layRiver(on: ground, paths, to: bottom + sides.filter { ground.row($0) > row + 6 }, from: 22, to: 30)
        let wanted = dice.between(150, 850)
        for cell in top { paths.best[cell] += 0.05 * abs(ground.place(cell).x - wanted) }
        layRiver(on: ground, paths, to: top + sides.filter { ground.row($0) < row - 14 }, from: 9, to: 22, isUphill: true)
    }

    private func crossings(on ground: RiverGround) -> [Int: [RiverCrossing]] {
        var found: [Int: [RiverCrossing]] = [:]
        func cell(_ point: PagePoint) -> Int? {
            let column = Int((point.x / RiverGround.size).rounded()), row = Int((point.y / RiverGround.size).rounded())
            guard let cell = ground.cell(column, row), ground.cost[cell].isFinite else { return nil }
            return cell
        }
        for line in roads {
            for index in stride(from: 14, to: line.count - 14, by: 3) {
                let a = line[index - 12], b = line[index + 12], place = line[index], along = a.distance(to: b)
                if along < 0.985 * 24 * MapRoad.step { continue }
                let across = PagePoint(x: -(b.y - a.y) / along, y: (b.x - a.x) / along)
                var near = 0
                firm.visit(around: place, reach: 62) { _, _ in near += 1 }
                let box = PageBox(left: place.x - 50, top: place.y - 50, right: place.x + 50, bottom: place.y + 50)
                if near > 34 || isOnPeak(box) { continue }
                guard let one = cell(PagePoint(x: place.x + 44 * across.x, y: place.y + 44 * across.y)),
                      let other = cell(PagePoint(x: place.x - 44 * across.x, y: place.y - 44 * across.y)) else { continue }
                found[one, default: []].append(RiverCrossing(place: place, across: across, to: other))
                found[other, default: []].append(RiverCrossing(place: place, across: across, to: one))
            }
        }
        return found
    }

    private func flow(from start: Int, on ground: RiverGround, _ crossings: [Int: [RiverCrossing]]) -> RiverPaths {
        var paths = RiverPaths(best: Array(repeating: .infinity, count: ground.cost.count), from: Array(repeating: -1, count: ground.cost.count))
        paths.best[start] = 0
        var queue = RiverQueue()
        queue.add(0, start)
        while let (gone, here) = queue.next() {
            if gone > paths.best[here] { continue }
            let column = ground.column(here), row = ground.row(here)
            for across in -1...1 {
                for down in -1...1 where across != 0 || down != 0 {
                    guard let there = ground.cell(column + across, row + down) else { continue }
                    let price = gone + (across != 0 && down != 0 ? 2.0.squareRoot() : 1) * ground.cost[there]
                    guard price < paths.best[there] else { continue }
                    (paths.best[there], paths.from[there], paths.under[there]) = (price, here, nil)
                    queue.add(price, there)
                }
            }
            for crossing in crossings[here] ?? [] where gone + 22 < paths.best[crossing.to] {
                (paths.best[crossing.to], paths.from[crossing.to], paths.under[crossing.to]) = (gone + 22, here, crossing)
                queue.add(gone + 22, crossing.to)
            }
        }
        return paths
    }

    @discardableResult
    private mutating func layRiver(on ground: RiverGround, _ paths: RiverPaths, to ends: [Int], from: Double, to: Double,
                                   isUphill: Bool = false) -> Bool {
        guard var here = ends.min(by: { paths.best[$0] < paths.best[$1] }), paths.best[here].isFinite else { return false }
        var path: [PagePoint] = [], under: [RiverCrossing] = []
        while paths.from[here] >= 0 {
            let place = ground.place(here)
            path.append(place)
            if let crossing = paths.under[here] {
                under.append(crossing)
                let middle = crossing.place, across = crossing.across
                let side = (place.x - middle.x) * across.x + (place.y - middle.y) * across.y > 0 ? 1.0 : -1
                for far in [30.0, 0, -30] {
                    path.append(PagePoint(x: middle.x + side * far * across.x, y: middle.y + side * far * across.y))
                }
            }
            here = paths.from[here]
        }
        path.append(ground.place(here))
        if country.bridges.count + under.count > 3 || path.count < 8 { return false }
        path.reverse()
        path = MapGeometry.evenly(worn(path, straightAt: under.map(\.place)), gap: 7)
        let river = MapWater(kind: .river, shape: isUphill ? path.reversed() : path, from: from, to: to)
        let spans = under.map { crossing -> MapBridge in
            let middle = crossing.place, across = crossing.across
            let nearest = river.shape.indices.min { river.shape[$0].distance(to: middle) < river.shape[$1].distance(to: middle) } ?? 0
            let half = river.width(at: nearest) / 2 + 13
            return MapBridge(start: PagePoint(x: middle.x - across.y * half, y: middle.y + across.x * half),
                             end: PagePoint(x: middle.x + across.y * half, y: middle.y - across.x * half))
        }
        if isWet(river, bridges: spans + country.bridges) { return false }
        country.water.append(river)
        country.bridges += spans
        return true
    }

    /// Wears the steps of the grid into bends, but leaves the water straight at a bridge.
    private func worn(_ path: [PagePoint], straightAt bridges: [PagePoint]) -> [PagePoint] {
        var path = path
        for _ in 0..<5 {
            let before = path
            for index in before.indices.dropFirst().dropLast() {
                let a = before[index - 1], b = before[index], c = before[index + 1]
                if bridges.contains(where: { $0.distance(to: b) < 34 }) { continue }
                path[index] = PagePoint(x: (a.x + 2 * b.x + c.x) / 4, y: (a.y + 2 * b.y + c.y) / 4)
            }
        }
        return path
    }

    /// Whether any road touches this water with no bridge under it.
    func isWet(_ water: MapWater, bridges: [MapBridge]) -> Bool {
        drawn.contains { point in
            water.holds(point, gap: MapRoad.half) && !bridges.contains { point.distance(from: $0.start, to: $0.end) < 5 }
        }
    }
}
