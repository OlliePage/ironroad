import Foundation

/// One of the drawings a map is put together from. Its shape is measured from the middle of its foot, where it stands, and
/// is one unit wide.
public struct MapDrawing: Sendable {
    public enum Kind: String, Sendable, CaseIterable { case mountain, rock, tree, clump, reeds, ground, island }

    public let name: String
    public let kind: Kind
    public let shape: [PagePoint]
    /// Where a rock's foot is worn into the ground. Empty for anything else.
    public let foot: [PagePoint]
    /// Its picture's box, in the same measure as the shape.
    public let picture: PageBox
    /// Its height, when it is one unit wide.
    public let tall: Double
    /// Its width in dots of the painted world map, which is how large it was drawn.
    let drawn: Double
    /// The highest point of the shape.
    let summit: PagePoint
    /// Where a tree or a clump meets the ground.
    let roots: [PagePoint]

    /// Every drawing. A piece of scenery is told by its place in this list.
    public static let all: [MapDrawing] = mapDrawingShapes.split(separator: "\n").compactMap { MapDrawing(line: $0) }

    static func places(of kinds: Kind...) -> [Int] { all.indices.filter { kinds.contains(all[$0].kind) } }
    static func places(named names: [String]) -> [Int] {
        names.compactMap { name in all.firstIndex { $0.name == name } }
    }

    private init?(line: Substring) {
        let parts = line.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count == 5, let kind = Kind(rawValue: String(parts[1])) else { return nil }
        let box = parts[2].split(separator: " ").compactMap { Double($0) }
        let outline = Self.points(parts[3])
        guard box.count == 4, outline.count > 2 else { return nil }
        let bounds = PageBox(outline)
        let wide = bounds.width
        guard wide > 0 else { return nil }
        // A tree stands on its trunk, which is not always its middle.
        var middle = (bounds.left + bounds.right) / 2
        if kind == .tree {
            let low = outline.filter { $0.y > bounds.bottom - 2.5 }.map(\.x)
            middle = low.reduce(0, +) / Double(low.count)
        }
        func measured(_ x: Double, _ y: Double) -> PagePoint {
            PagePoint(x: (x - middle) / wide, y: (y - bounds.bottom) / wide)
        }
        let shape = outline.map { measured($0.x, $0.y) }
        let corner = measured(box[0], box[1]), opposite = measured(box[2], box[3])
        name = String(parts[0])
        self.kind = kind
        self.shape = shape
        foot = Self.points(parts[4]).map { measured($0.x, $0.y) }
        picture = PageBox(left: corner.x, top: corner.y, right: opposite.x, bottom: opposite.y)
        tall = bounds.height / wide
        drawn = wide
        summit = shape.min { $0.y < $1.y } ?? shape[0]
        roots = shape.filter { $0.y > -0.12 * bounds.height / wide }
    }

    private static func points(_ text: Substring) -> [PagePoint] {
        let numbers = text.split(separator: " ").compactMap { Double($0) }
        return stride(from: 0, to: numbers.count - 1, by: 2).map { PagePoint(x: numbers[$0], y: numbers[$0 + 1]) }
    }
}

/// A drawing standing on a map.
public struct SceneryPiece: Hashable, Sendable {
    /// Its place in `MapDrawing.all`.
    public let drawing: Int
    /// The middle of its foot.
    public let foot: PagePoint
    public let width: Double
    public let isFlipped: Bool

    init(_ drawing: Int, x: Double, y: Double, width: Double, isFlipped: Bool = false) {
        self.drawing = drawing
        foot = PagePoint(x: Self.toTenth(x), y: Self.toTenth(y))
        self.width = Self.toTenth(width)
        self.isFlipped = isFlipped
    }

    private static func toTenth(_ value: Double) -> Double { (value * 10).rounded() / 10 }

    public var kind: MapDrawing.Kind { MapDrawing.all[drawing].kind }

    /// A place on the drawing, as a place on the page.
    public func place(_ point: PagePoint) -> PagePoint {
        PagePoint(x: foot.x + point.x * (isFlipped ? -width : width), y: foot.y + point.y * width)
    }

    public var outline: [PagePoint] { MapDrawing.all[drawing].shape.map(place) }
    public var box: PageBox { PageBox(outline) }
    /// Its picture's place on the page, which is a little more than its outline.
    public var frame: PageBox {
        let picture = MapDrawing.all[drawing].picture
        return PageBox([place(PagePoint(x: picture.left, y: picture.top)), place(PagePoint(x: picture.right, y: picture.bottom))])
    }
    /// The line where a rock is worn into the ground, a point every three units or so.
    public var wornFoot: [PagePoint] { MapGeometry.evenly(MapDrawing.all[drawing].foot.map(place), gap: 3.2) }
    public var summit: PagePoint { place(MapDrawing.all[drawing].summit) }
    /// Everywhere it meets the ground. A clump is several trees wide, so its middle alone will not do.
    var roots: [PagePoint] { [foot] + MapGeometry.edge(MapDrawing.all[drawing].roots.map(place)) }
}
