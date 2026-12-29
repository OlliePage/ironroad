import Foundation

/// A place on a map's page, which is 1,000 units across whatever the screen. Down is more.
public struct PagePoint: Codable, Hashable, Sendable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) { (self.x, self.y) = (x, y) }

    public func distance(to other: PagePoint) -> Double {
        let across = x - other.x, down = y - other.y
        return (across * across + down * down).squareRoot()
    }

    /// The place this share of the way to the other: 0 is here and 1 is there.
    func towards(_ other: PagePoint, _ share: Double) -> PagePoint {
        PagePoint(x: x + (other.x - x) * share, y: y + (other.y - y) * share)
    }

    /// How far it is from a straight piece of line.
    func distance(from a: PagePoint, to b: PagePoint) -> Double {
        let across = b.x - a.x, down = b.y - a.y
        let square = across * across + down * down
        guard square > 0 else { return distance(to: a) }
        let along = ((x - a.x) * across + (y - a.y) * down) / square
        return distance(to: a.towards(b, min(1, max(0, along))))
    }
}

/// An upright box on the page.
public struct PageBox: Hashable, Sendable {
    public let left: Double
    public let top: Double
    public let right: Double
    public let bottom: Double

    public init(left: Double, top: Double, right: Double, bottom: Double) {
        (self.left, self.top, self.right, self.bottom) = (left, top, right, bottom)
    }

    /// The smallest that holds them all.
    init(_ points: [PagePoint]) {
        var (left, top) = (Double.infinity, Double.infinity)
        var (right, bottom) = (-Double.infinity, -Double.infinity)
        for point in points {
            left = min(left, point.x)
            top = min(top, point.y)
            right = max(right, point.x)
            bottom = max(bottom, point.y)
        }
        self.init(left: left, top: top, right: right, bottom: bottom)
    }

    public var width: Double { right - left }
    public var height: Double { bottom - top }
    public var middle: PagePoint { PagePoint(x: (left + right) / 2, y: (top + bottom) / 2) }

    func isApart(from other: PageBox, by gap: Double = 0) -> Bool {
        if right + gap <= other.left || other.right + gap <= left { return true }
        return bottom + gap <= other.top || other.bottom + gap <= top
    }

    func holds(_ point: PagePoint) -> Bool {
        left <= point.x && point.x <= right && top <= point.y && point.y <= bottom
    }

    func grown(by edge: Double) -> PageBox {
        PageBox(left: left - edge, top: top - edge, right: right + edge, bottom: bottom + edge)
    }
}

enum MapGeometry {
    static func length(_ line: [PagePoint]) -> Double {
        var total = 0.0
        for index in line.indices.dropFirst() { total += line[index - 1].distance(to: line[index]) }
        return total
    }

    /// How a steady hand strays along a line, between about -1 and 1.
    static func wander(_ index: Int, _ start: Double) -> Double {
        0.55 * sin(Double(index) * 0.55 + start) + 0.35 * sin(Double(index) * 0.23 + 2 * start)
    }

    static func isInside(_ point: PagePoint, _ polygon: [PagePoint]) -> Bool {
        guard var from = polygon.last else { return false }
        var isInside = false
        for to in polygon {
            if (from.y > point.y) != (to.y > point.y) {
                let share = (point.y - from.y) / (to.y - from.y)
                if point.x < (to.x - from.x) * share + from.x { isInside.toggle() }
            }
            from = to
        }
        return isInside
    }

    /// A shape's outline again, with no two neighbours further apart than the gap.
    static func edge(_ polygon: [PagePoint], gap: Double = 9) -> [PagePoint] {
        var dense: [PagePoint] = []
        for index in polygon.indices {
            let a = polygon[index], b = polygon[(index + 1) % polygon.count]
            let parts = max(1, Int((a.distance(to: b) / gap).rounded(.up)))
            for part in 0..<parts { dense.append(a.towards(b, Double(part) / Double(parts))) }
        }
        return dense
    }

    /// The same line with its points an equal distance apart, its ends where they were.
    static func evenly(_ line: [PagePoint], gap: Double) -> [PagePoint] {
        evenly(line.map { MapStep(place: $0, metres: 0) }, gap: gap).map(\.place)
    }

    static func evenly(_ line: [MapStep], gap: Double) -> [MapStep] {
        let parts = max(1, Int((length(line.map(\.place)) / gap).rounded(.toNearestOrEven)))
        return evenly(line, parts: parts)
    }

    static func evenly(_ line: [MapStep], parts: Int) -> [MapStep] {
        guard line.count > 1, let first = line.first, let last = line.last else { return line }
        let total = length(line.map(\.place))
        var even = [first]
        var gone = 0.0, index = 0
        for part in 1..<max(1, parts) {
            let target = total * Double(part) / Double(parts)
            var step = line[index].place.distance(to: line[index + 1].place)
            while index < line.count - 2, gone + step < target {
                gone += step
                index += 1
                step = line[index].place.distance(to: line[index + 1].place)
            }
            even.append(line[index].towards(line[index + 1], step > 0 ? (target - gone) / step : 0))
        }
        return even + [last]
    }
}

/// A place on the way, and how far had been covered there.
struct MapStep: Equatable, Sendable {
    var place: PagePoint
    var metres: Double

    func towards(_ other: MapStep, _ share: Double) -> MapStep {
        MapStep(place: place.towards(other.place, share), metres: metres + (other.metres - metres) * share)
    }
}

/// Finds the points near a place without looking at them all.
struct MapNear: Sendable {
    private static let cell = 24.0, reach = 240.0
    private let columns: Int
    private let rows: Int
    private var cells: [[Int32]]
    private(set) var points: [PagePoint] = []
    private var names: [Int] = []

    init(height: Double) {
        columns = Int((1_000 + 2 * Self.reach) / Self.cell) + 1
        rows = Int((height + 2 * Self.reach) / Self.cell) + 1
        cells = Array(repeating: [], count: columns * rows)
    }

    init(_ points: [PagePoint], height: Double) {
        self.init(height: height)
        for (index, point) in points.enumerated() { add(point, as: index) }
    }

    /// A place off the page is kept in the nearest cell at its edge.
    private func columnAt(_ x: Double) -> Int { Int(min(Double(columns - 1), max(0, (x + Self.reach) / Self.cell))) }
    private func rowAt(_ y: Double) -> Int { Int(min(Double(rows - 1), max(0, (y + Self.reach) / Self.cell))) }

    mutating func add(_ point: PagePoint, as name: Int) {
        cells[rowAt(point.y) * columns + columnAt(point.x)].append(Int32(points.count))
        points.append(point)
        names.append(name)
    }

    /// Every point inside the box, until the visitor says stop by answering false.
    func visit(_ box: PageBox, _ visitor: (PagePoint, Int) -> Bool) {
        guard !points.isEmpty, box.left <= box.right, box.top <= box.bottom else { return }
        for row in rowAt(box.top)...rowAt(box.bottom) {
            for column in columnAt(box.left)...columnAt(box.right) {
                for index in cells[row * columns + column] {
                    let point = points[Int(index)]
                    if box.holds(point), !visitor(point, names[Int(index)]) { return }
                }
            }
        }
    }

    /// Every point no further away than the reach.
    func visit(around place: PagePoint, reach: Double, _ visitor: (Double, Int) -> Void) {
        let box = PageBox(left: place.x - reach, top: place.y - reach, right: place.x + reach, bottom: place.y + reach)
        visit(box) { point, name in
            let gap = place.distance(to: point)
            if gap <= reach { visitor(gap, name) }
            return true
        }
    }

    /// The distance to the nearest, or infinity if none is within reach.
    func distance(_ place: PagePoint, reach: Double) -> Double {
        var least = Double.infinity
        visit(around: place, reach: reach) { gap, _ in least = min(least, gap) }
        return least
    }

    func hasAny(in box: PageBox) -> Bool {
        var found = false
        visit(box) { _, _ in
            found = true
            return false
        }
        return found
    }
}

/// The dice a map is laid with. The same seed gives the same throws on every device, and each part of the work has dice of
/// its own, so that one more tree does not move every rock.
struct MapDice {
    private var stream: SeededStream

    init(seed: UInt64, for work: String) { stream = SeededStream(seed: seed, name: "inked-map/" + work) }

    /// From 0 up to 1.
    mutating func throwOne() -> Double { stream.nextUnit() }
    mutating func between(_ low: Double, _ high: Double) -> Double { low + (high - low) * stream.nextUnit() }
    /// A whole number under this one.
    mutating func below(_ count: Int) -> Int { Int(stream.next() % UInt64(max(1, count))) }
    mutating func isHeads() -> Bool { stream.nextUnit() < 0.5 }
    mutating func pick<Thing>(_ things: [Thing]) -> Thing { things[below(things.count)] }

    mutating func shuffle<Thing>(_ things: inout [Thing]) {
        var last = things.count - 1
        while last > 0 {
            things.swapAt(last, below(last + 1))
            last -= 1
        }
    }

    /// This many different ones, in the order they came up.
    mutating func pick<Thing>(_ count: Int, of things: [Thing]) -> [Thing] {
        var things = things
        let count = min(count, things.count)
        for index in 0..<count { things.swapAt(index, index + below(things.count - index)) }
        return Array(things.prefix(count))
    }
}

/// Slow, smooth hills between 0 and 1.
struct MapHills {
    private static let first = -4, side = 28
    private let size: Double
    private let heights: [Double]

    init(_ dice: inout MapDice, size: Double) {
        self.size = size
        var heights: [Double] = []
        for _ in 0..<(Self.side * Self.side) { heights.append(dice.throwOne()) }
        self.heights = heights
    }

    private func height(_ column: Int, _ row: Int) -> Double {
        let (column, row) = (column - Self.first, row - Self.first)
        guard 0..<Self.side ~= column, 0..<Self.side ~= row else { return 0.5 }
        return heights[column * Self.side + row]
    }

    func callAsFunction(_ x: Double, _ y: Double) -> Double {
        let across = x / size, down = y / size
        let left = across.rounded(.down), above = down.rounded(.down)
        let column = Int(left), row = Int(above)
        let u = Self.eased(across - left), v = Self.eased(down - above)
        let top = height(column, row) * (1 - u) + height(column + 1, row) * u
        let bottom = height(column, row + 1) * (1 - u) + height(column + 1, row + 1) * u
        return top * (1 - v) + bottom * v
    }

    private static func eased(_ share: Double) -> Double { share * share * (3 - 2 * share) }
}
