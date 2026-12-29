import Foundation

/// Water on the page: a lake's shore, or a river's middle line.
public struct MapWater: Equatable, Sendable {
    public enum Kind: Sendable { case lake, river }

    public let kind: Kind
    public let shape: [PagePoint]
    let from: Double, to: Double

    static func lake(_ shore: [PagePoint]) -> MapWater { MapWater(kind: .lake, shape: shore, from: 0, to: 0) }

    /// A river's width at one of its points.
    public func width(at index: Int) -> Double { from + (to - from) * Double(index) / Double(max(1, shape.count - 1)) }

    /// Its edge as a pen would draw it: corners rounded, and never quite straight.
    public var outline: [PagePoint] {
        switch kind {
        case .lake:
            var round = shape
            for _ in 0..<2 {
                round = round.indices.flatMap { index -> [PagePoint] in
                    let here = round[index], next = round[(index + 1) % round.count]
                    return [here.towards(next, 0.25), here.towards(next, 0.75)]
                }
            }
            round = Array(MapGeometry.evenly(round + round.prefix(1), gap: 5).dropLast())
            guard !round.isEmpty else { return [] }
            let count = Double(round.count)
            let middle = PagePoint(x: round.reduce(0) { $0 + $1.x } / count, y: round.reduce(0) { $0 + $1.y } / count)
            return round.enumerated().map { index, point in
                let bay = 1.5 * MapGeometry.wander(index, 0.4) + 1.1 * sin(Double(index) * 1.9)
                return middle.towards(point, 1 + bay / max(1, middle.distance(to: point)))
            }
        case .river:
            var near: [PagePoint] = [], far: [PagePoint] = []
            for index in shape.indices {
                let before = shape[max(0, index - 1)], after = shape[min(shape.count - 1, index + 1)]
                let along = max(0.001, before.distance(to: after)), step = Double(index)
                let half = width(at: index) / 2 * (1 + 0.16 * sin(step * 0.55) + 0.1 * sin(step * 0.23))
                let across = (after.x - before.x) / along * half, down = (after.y - before.y) / along * half
                near.append(PagePoint(x: shape[index].x - down, y: shape[index].y + across))
                far.append(PagePoint(x: shape[index].x + down, y: shape[index].y - across))
            }
            return near + far.reversed()
        }
    }

    public func holds(_ point: PagePoint, gap: Double = 0) -> Bool {
        switch kind {
        case .lake:
            return MapGeometry.isInside(point, shape) || (gap > 0 && shape.contains { $0.distance(to: point) < gap })
        case .river:
            for index in shape.indices.dropLast() {
                let reach = width(at: index) / 2 + gap
                let a = shape[index], b = shape[index + 1]
                // Most of a river is nowhere near, and this is asked a great many times.
                if abs(a.x - point.x) > reach + 20 || abs(a.y - point.y) > reach + 20 { continue }
                if point.distance(from: a, to: b) < reach { return true }
            }
            return false
        }
    }
}

public struct MapBridge: Equatable, Sendable {
    public let start: PagePoint
    public let end: PagePoint

    static let longest = 90.0
    var box: PageBox { PageBox([start, end]) }
}

/// A mountain that a run's levels ask for, as the land needs to know it: where along the way it belongs, how tall it is and how
/// much room its name takes. `LevelMountain` alone decides which there are, how tall and in what words.
public struct MapPeak: Equatable, Sendable {
    public let id: String
    public let atMetres: Double
    /// In units of the page.
    public let tall: Double
    public let nameWidth: Double

    public init(id: String, atMetres: Double, tall: Double, nameWidth: Double) {
        (self.id, self.atMetres, self.tall, self.nameWidth) = (id, atMetres, tall, nameWidth)
    }
}

/// That mountain, standing. Nothing is ever in front of it.
public struct StandingPeak: Equatable, Sendable {
    public let id: String
    public let rock: SceneryPiece
    /// Room for its name.
    public let name: PageBox
    /// The rock's, kept because every piece of the country asks after them.
    let box: PageBox
    public let summit: PagePoint
    /// Its flag's height above the summit.
    public static let flag = 40.0
    static let nameHeight = 62.0
    var tall: Double { rock.width * MapDrawing.all[rock.drawing].tall }

    init(id: String, rock: SceneryPiece, name: PageBox) {
        (self.id, self.rock, self.name) = (id, rock, name)
        box = rock.box
        summit = rock.summit
    }
    /// A rock no higher than this would be hidden by its name, so the name goes under its foot.
    static let tooLow = 90.0
}

/// Everything on a page but the way: once laid it stays where it is.
public struct MapCountry: Equatable, Sendable {
    public internal(set) var water: [MapWater] = []
    public internal(set) var bridges: [MapBridge] = []
    public internal(set) var peaks: [StandingPeak] = []
    public internal(set) var mountains: [SceneryPiece] = []
    /// Trees and clumps. They may stand in front of a little of the road, and hide it.
    public internal(set) var trees: [SceneryPiece] = []
    public internal(set) var rocks: [SceneryPiece] = []
    public internal(set) var islands: [SceneryPiece] = []
    public internal(set) var reeds: [SceneryPiece] = []
    /// Heather, which lies flat under everything.
    public internal(set) var heather: [SceneryPiece] = []

    /// Everything that stands up, the furthest away first, so that a nearer piece is drawn over it.
    public var standing: [SceneryPiece] {
        let all = mountains + peaks.map(\.rock) + trees + rocks + islands + reeds
        return all.sorted { ($0.foot.y, $0.foot.x, $0.drawing) < ($1.foot.y, $1.foot.x, $1.drawing) }
    }
}

/// Lays the country round a road that is already there. The road never moves for it.
///
/// The order and the clearances are those of the approved proof, `tools/art/run_map_layout.py`.
struct MapLand {
    static let mountainClear = 16.0, treeClear = 20.0, mostHidden = 48.0

    let way: MapRoad
    /// The roads on the page. They are the way itself, but on the lake they are the road round it.
    let roads: [[PagePoint]]
    let height: Double
    let seed: UInt64
    /// Where a new route has got to. It may go anywhere from here, so nothing large stands close.
    let tip: PagePoint?
    /// The painted lake: its middle and how far it reaches.
    let paintedLake: (middle: PagePoint, wide: Double, tall: Double)?
    /// Where something else will be written over the map.
    let written: PageBox?

    var country = MapCountry()

    /// Every point of the roads, and of the way.
    let drawn: [PagePoint]
    let firm: MapNear
    let road: MapNear
    let hills: MapHills, woods: MapHills, heath: MapHills, pines: MapHills

    var shore: MapNear
    /// Each mountain's shape and box, kept because they are asked for so often.
    var forms: [(shape: [PagePoint], box: PageBox)] = []
    var treeBoxes: [PageBox] = [], heatherBoxes: [PageBox] = []
    /// Of rocks, reeds and islands.
    var rockBoxes: [PageBox] = []
    /// The points of road that a tree stands in front of.
    var hidden: Set<Int> = []

    init(way: MapRoad, roads: [[PagePoint]]?, height: Double, seed: UInt64, tip: PagePoint?,
         paintedLake: (middle: PagePoint, wide: Double, tall: Double)? = nil, written: PageBox? = nil) {
        self.way = way
        self.roads = roads ?? way.lines
        self.height = height
        self.seed = seed
        self.tip = tip
        self.paintedLake = paintedLake
        self.written = written
        var drawn = self.roads.flatMap { MapGeometry.evenly($0, gap: MapRoad.step) }
        // A run that has not moved stands on a road of one point.
        if drawn.isEmpty { drawn = way.points }
        self.drawn = drawn
        firm = MapNear(drawn, height: height)
        road = roads == nil ? firm : MapNear(drawn + way.points, height: height)
        shore = MapNear(height: height)
        var dice = MapDice(seed: seed, for: "country")
        hills = MapHills(&dice, size: 230)
        woods = MapHills(&dice, size: 120)
        heath = MapHills(&dice, size: 150)
        pines = MapHills(&dice, size: 260)
    }

    /// All of it, from nothing. The peaks come tallest first.
    mutating func lay(_ peaks: [MapPeak]) {
        if let paintedLake {
            let lean = [0.6, 3.9, 1.2, 2.0]
            country.water = [.lake(shoreline(round: paintedLake.middle, wide: paintedLake.wide, tall: paintedLake.tall, lean: lean))]
        }
        // One that had to be smaller to find room still stands above those that ask for less.
        var highest = Double.infinity
        for peak in peaks {
            place(peak, noTallerThan: highest)
            highest = country.peaks.map(\.tall).min() ?? highest
        }
        placeWater()
        placeIslands()
        placeMountains()
        placeTrees()
        placeRocks()
        placeReedsAndHeather()
        fillEmptyGround()
        let further: (SceneryPiece, SceneryPiece) -> Bool = { ($0.foot.y, $0.foot.x) < ($1.foot.y, $1.foot.x) }
        country.mountains.sort(by: further)
        country.trees.sort(by: further)
        country.rocks.sort(by: further)
        country.islands.sort(by: further)
        country.reeds.sort(by: further)
        country.heather.sort(by: further)
    }

    // MARK: questions

    /// Whether a shape keeps this far from the edge of every road, and has none inside it.
    func isClearOfRoad(_ shape: [PagePoint], by gap: Double) -> Bool {
        let reach = gap + MapRoad.half, box = PageBox(shape)
        guard road.hasAny(in: box.grown(by: reach)) else { return true }
        for point in MapGeometry.edge(shape) where road.distance(point, reach: reach) < reach { return false }
        var isClear = true
        road.visit(box) { point, _ in
            if MapGeometry.isInside(point, shape) { isClear = false }
            return isClear
        }
        return isClear
    }

    func isInWater(_ point: PagePoint, gap: Double = 0) -> Bool { country.water.contains { $0.holds(point, gap: gap) } }

    /// Whether it would cover a level's mountain, its name or its flag.
    func isOnPeak(_ box: PageBox, gap: Double = 0) -> Bool {
        country.peaks.contains { peak in
            let top = peak.summit
            let flag = PageBox(left: top.x - 12, top: top.y - StandingPeak.flag, right: top.x + 36, bottom: top.y)
            return [peak.name, peak.box, flag].contains { !box.isApart(from: $0, by: gap) }
        }
    }

    func isOnBridge(_ box: PageBox) -> Bool { country.bridges.contains { !box.isApart(from: $0.box, by: 14) } }

    // MARK: levels

    /// Only the drawings that come down to the ground on both sides can stand alone.
    private static let lone = MapDrawing.places(named: ["pyramid", "fan", "scar", "crown", "headland", "bluff"])

    /// Stands a level's mountain as near its place on the way as there is room for it, and smaller only where there is none.
    /// With no room at all it is left out, and the strip and the finish page still tell its levels.
    mutating func place(_ peak: MapPeak, noTallerThan highest: Double = .infinity) {
        var dice = MapDice(seed: seed, for: "peak" + peak.id)
        var drawings = Self.lone
        dice.shuffle(&drawings)
        let taken = Set(country.peaks.map(\.rock.drawing)), here = way.point(atMetres: peak.atMetres)
        drawings.removeAll { taken.contains($0) }
        // A level told under other words is better than one left out.
        for written in written == nil ? [nil] : [written, nil] {
            for reach in [180.0, 230, 330, 430] {
                for share in [1, 0.92, 0.84, 0.76, 0.68, 0.6] {
                    if let found = nearest(peak, tall: min(highest, peak.tall * share), to: here, reach: reach, drawings, clearOf: written) {
                        country.peaks.append(found)
                        return
                    }
                }
            }
        }
    }

    private func nearest(_ peak: MapPeak, tall: Double, to here: PagePoint, reach: Double, _ drawings: [Int], clearOf written: PageBox?) -> StandingPeak? {
        var best: (ring: Double, peak: StandingPeak)?
        for index in drawings {
            let drawing = MapDrawing.all[index], size = tall / drawing.tall
            // Enlarged much further, its pen strokes would be broader than its neighbours'.
            if size > 2.6 * drawing.drawn || size > 290 { continue }
            for ring in stride(from: 50, to: min(best?.ring ?? .infinity, reach + 150), by: 18) {
                if let found = stand(peak, index, size: size, ring: ring, round: here, reach: reach, clearOf: written) {
                    best = (ring, found)
                    break
                }
            }
        }
        return best?.peak
    }

    private func stand(_ peak: MapPeak, _ drawing: Int, size: Double, ring: Double, round here: PagePoint, reach: Double,
                       clearOf written: PageBox?) -> StandingPeak? {
        for turn in stride(from: 0.0, to: 360, by: 20) {
            let angle = turn * .pi / 180
            let rock = SceneryPiece(drawing, x: here.x + ring * cos(angle), y: here.y + ring * sin(angle) + size * 0.3, width: size)
            if let found = standing(peak, on: rock, near: here, reach: reach, clearOf: written) { return found }
        }
        return nil
    }

    private func standing(_ peak: MapPeak, on rock: SceneryPiece, near here: PagePoint, reach: Double, clearOf written: PageBox?) -> StandingPeak? {
        let shape = rock.outline, box = PageBox(shape), top = rock.summit, flag = StandingPeak.flag
        let middle = min(max(top.x, box.left + 40), box.right - 40), half = peak.nameWidth / 2
        let under = rock.foot.y - top.y > StandingPeak.tooLow ? top.y + 22 : box.bottom + 4
        let name = PageBox(left: middle - half, top: under, right: middle + half, bottom: under + StandingPeak.nameHeight)
        let whole = PageBox(left: min(box.left, name.left), top: top.y - flag, right: max(box.right, name.right), bottom: max(box.bottom, name.bottom))
        let page = PageBox(left: 6, top: 6, right: MapPage.width - 6, bottom: height - 6)
        guard page.holds(PagePoint(x: whole.left, y: whole.top)), page.holds(PagePoint(x: whole.right, y: whole.bottom)) else { return nil }
        if let written, !whole.isApart(from: written) { return nil }
        if isOnPeak(whole, gap: 8) || isOnBridge(whole) { return nil }
        guard shape.contains(where: { $0.distance(to: here) <= reach }) else { return nil }
        if road.hasAny(in: name.grown(by: MapRoad.half + 4)) { return nil }
        let pole = PageBox(left: top.x - 6, top: top.y - flag, right: top.x + 32, bottom: top.y)
        if road.hasAny(in: pole.grown(by: MapRoad.half)) { return nil }
        guard isClearOfRoad(shape, by: Self.mountainClear) else { return nil }
        if MapGeometry.edge(shape, gap: 14).contains(where: { isInWater($0, gap: 5) }) { return nil }
        return StandingPeak(id: peak.id, rock: rock, name: name)
    }

    // MARK: mountains

    private static let ranges = MapDrawing.places(of: .mountain)
    /// Snow catches the eye, so a snowy drawing seen twice looks like a pattern sooner than bare rock does.
    private static let snowy = Set(MapDrawing.places(named: ["massif", "twins", "snowback"]))

    /// Ranges first, then single peaks, then foothills in the gaps. Every drawing is enlarged by much the same amount, so its
    /// pen strokes match its neighbours'.
    private mutating func placeMountains() {
        var dice = MapDice(seed: seed, for: "mountains")
        let tiers: [(drawn: ClosedRange<Double>, grow: Double, least: Double)] = [
            (140.0.nextUp...1_000, 2.1, 0.46), (95.0.nextUp...185, 2.2, 0.41), (0...125, 2.05, 0.37), (0...125, 1.65, 0.35), (0...110, 1.3, 0.32)
        ]
        for tier in tiers {
            let drawings = Self.ranges.filter { tier.drawn ~= MapDrawing.all[$0].drawn }
            guard !drawings.isEmpty else { continue }
            let sizes = drawings.reduce(0.0) { $0 + MapDrawing.all[$1].drawn }
            let gap = 0.42 * tier.grow * sizes / Double(drawings.count), down = gap * 0.7
            var spots: [PagePoint] = []
            for column in -1..<(Int(MapPage.width / gap) + 2) {
                for row in 1..<(Int((height + 90) / down) + 1) {
                    let x = Double(column) * gap + dice.between(-0.45, 0.45) * gap
                    spots.append(PagePoint(x: x, y: (Double(row) + dice.between(-0.45, 0.45)) * down))
                }
            }
            dice.shuffle(&spots)
            for spot in spots {
                let rise = 0.6 * hills(spot.x, spot.y) + 0.55 * (1 - spot.y / height)
                if spot.y < 40 || rise < tier.least { continue }
                for drawing in dice.pick(3, of: drawings) {
                    let near = 0.84 + 0.28 * spot.y / height
                    let size = MapDrawing.all[drawing].drawn * tier.grow * near * dice.between(0.94, 1.06)
                    if stand(SceneryPiece(drawing, x: spot.x, y: spot.y, width: size)) { break }
                }
            }
        }
    }

    private mutating func stand(_ piece: SceneryPiece) -> Bool {
        let shape = piece.outline, box = PageBox(shape)
        if box.bottom < 30 || box.right < 0 || box.left > MapPage.width || isOnPeak(box, gap: 4) { return false }
        if let tip, box.grown(by: 105).holds(tip) { return false }
        let isSnowy = Self.snowy.contains(piece.drawing)
        let same = country.mountains.filter { $0.drawing == piece.drawing }
        if same.count >= (isSnowy ? 2 : 3) { return false }
        if same.contains(where: { $0.foot.distance(to: piece.foot) < (isSnowy ? 560 : 300) }) { return false }
        for (other, form) in zip(country.mountains, forms) where !box.isApart(from: form.box) {
            if !canStandTogether(piece, shape, other, form.shape) { return false }
        }
        guard isClearOfRoad(shape, by: Self.mountainClear) else { return false }
        var isWet = false
        shore.visit(box) { point, _ in
            isWet = isWet || MapGeometry.isInside(point, shape)
            return !isWet
        }
        if isWet || MapGeometry.edge(shape, gap: 14).contains(where: { isInWater($0, gap: 5) }) { return false }
        country.mountains.append(piece)
        forms.append((shape, box))
        return true
    }

    /// A mountain may stand in front of another so long as the top of the one behind is still seen.
    private func canStandTogether(_ piece: SceneryPiece, _ shape: [PagePoint], _ other: SceneryPiece, _ otherShape: [PagePoint]) -> Bool {
        let isInFront = other.foot.y < piece.foot.y
        let behind = isInFront ? other : piece, cover = isInFront ? shape : otherShape
        if abs(piece.foot.y - other.foot.y) < 20 { return false }
        let peak = behind.summit, tall = behind.foot.y - peak.y, side = behind.width * 0.13
        var seen = [0, 0.2, 0.45].map { PagePoint(x: peak.x, y: peak.y + tall * $0) }
        seen += [-side, side].map { PagePoint(x: peak.x + $0, y: peak.y + tall * 0.42) }
        if seen.contains(where: { MapGeometry.isInside($0, cover) }) { return false }
        return abs(piece.summit.x - other.summit.x) >= 0.16 * piece.width
    }

    // MARK: trees

    private static let pineTrees = MapDrawing.places(named: [
        "spires", "firs", "pair", "scots", "young", "sentinel", "giant", "spruce", "lone", "guard", "trio"
    ])
    private static let broadTrees = MapDrawing.places(named: ["round", "oak", "elm", "tall", "cedar", "larch", "thicket", "grove", "scots"])
    private static let anyTrees = MapDrawing.places(named: ["pair", "oak", "firs", "spires", "scots", "round", "young"])

    /// Woods where the ground is good for them, thicker along a shore and at a mountain's foot.
    private mutating func placeTrees() {
        var dice = MapDice(seed: seed, for: "trees")
        var spots: [PagePoint] = []
        for column in -1..<42 {
            for row in 3..<(Int(height / 23) + 3) {
                let x = Double(column) * 25 + dice.between(-11, 11)
                spots.append(PagePoint(x: x, y: Double(row) * 23 + dice.between(-10, 10)))
            }
        }
        dice.shuffle(&spots)
        for spot in spots {
            let wood = woods(spot.x, spot.y), luck = dice.throwOne(), lean = dice.between(-0.16, 0.16)
            var isWanted = wood > 0.57 || luck < 0.08
            if !isWanted, wood > 0.36 { isWanted = shore.distance(spot, reach: 34) < 34 || isAtMountainFoot(spot) }
            if !isWanted { continue }
            let isPine = pines(spot.x, spot.y) + (spot.y < 0.45 * height ? 0.22 : -0.05) + lean > 0.5
            plant(dice.pick(isPine ? Self.pineTrees : Self.broadTrees), at: spot, &dice)
        }
    }

    private func isAtMountainFoot(_ spot: PagePoint) -> Bool {
        for (piece, form) in zip(country.mountains, forms) {
            let below = spot.y - piece.foot.y
            if -6 < below, below < 26, form.box.left - 14 < spot.x, spot.x < form.box.right + 14 { return true }
        }
        return false
    }

    @discardableResult private mutating func plant(_ drawing: Int, at spot: PagePoint, _ dice: inout MapDice) -> Bool {
        let near = 0.76 + 0.42 * spot.y / height
        let width = MapDrawing.all[drawing].drawn * 1.62 * near * dice.between(0.9, 1.1)
        let piece = SceneryPiece(drawing, x: spot.x, y: spot.y, width: width, isFlipped: dice.isHeads())
        let shape = piece.outline, box = PageBox(shape), foot = piece.foot
        if foot.y > height + 26 || box.right < 0 || box.left > MapPage.width || isOnPeak(box) || isOnBridge(box) { return false }
        let clear = MapRoad.half + Self.treeClear + 4
        if piece.roots.contains(where: { road.distance($0, reach: clear) < clear }) { return false }
        let feet = [foot, PagePoint(x: box.left + 3, y: foot.y), PagePoint(x: box.right - 3, y: foot.y)]
        if feet.contains(where: { isInWater($0, gap: 5) }) { return false }
        for form in forms where form.box.holds(foot) {
            if MapGeometry.isInside(foot, form.shape) { return false }
        }
        for (other, otherBox) in zip(country.trees, treeBoxes) where !box.isApart(from: otherBox) {
            if abs(other.foot.x - foot.x) < 0.36 * (other.width + width) / 1.6, abs(other.foot.y - foot.y) < 11 { return false }
        }
        let behind = roadBehind(shape, box)
        guard canHide(behind) else { return false }
        hidden.formUnion(behind)
        country.trees.append(piece)
        treeBoxes.append(box)
        return true
    }

    func roadBehind(_ shape: [PagePoint], _ box: PageBox) -> [Int] {
        var behind: [Int] = []
        road.visit(box) { point, name in
            if MapGeometry.isInside(point, shape) { behind.append(name) }
            return true
        }
        return behind
    }

    /// A tree may stand in front of a little of the road, but a row of them may not hide it, and never where it starts or ends.
    private func canHide(_ behind: [Int]) -> Bool {
        guard var first = behind.min(), var last = behind.max() else { return true }
        for name in hidden where behind.contains(where: { abs($0 - name) < 14 }) { (first, last) = (min(first, name), max(last, name)) }
        if Double(last - first + 2) * MapRoad.step > Self.mostHidden - 12 { return false }
        guard let start = way.points.first, let end = way.points.last else { return true }
        return !behind.contains { name in
            let point = road.points[name]
            return point.distance(to: start) < 60 || point.distance(to: end) < 60
        }
    }

    // MARK: low things

    private static let rockDrawings = MapDrawing.places(of: .rock)
    private static let reedDrawings = MapDrawing.places(of: .reeds)
    private static let heatherDrawings = MapDrawing.places(of: .ground)

    /// Rocks, reeds and heather keep off the road altogether.
    private mutating func putDown(_ piece: SceneryPiece, gap: Double = 5) -> Bool {
        let shape = piece.outline, box = PageBox(shape)
        if box.bottom > height + 40 || box.right < 0 || box.left > MapPage.width || isOnPeak(box) || isOnBridge(box) { return false }
        guard isClearOfRoad(shape, by: gap) else { return false }
        let edge = MapGeometry.edge(shape, gap: 14), kind = piece.kind
        if kind != .reeds, edge.contains(where: { isInWater($0, gap: 4) }) { return false }
        for form in forms where !box.isApart(from: form.box) {
            if edge.contains(where: { MapGeometry.isInside($0, form.shape) }) { return false }
        }
        if kind == .ground {
            if heatherBoxes.contains(where: { !box.isApart(from: $0, by: 3) }) { return false }
            country.heather.append(piece)
            heatherBoxes.append(box)
            return true
        }
        let apart = kind == .rock ? -6.0 : 3
        if treeBoxes.contains(where: { !box.isApart(from: $0, by: apart) }) { return false }
        if rockBoxes.contains(where: { !box.isApart(from: $0, by: apart) }) { return false }
        if kind == .rock { country.rocks.append(piece) } else { country.reeds.append(piece) }
        rockBoxes.append(box)
        return true
    }

    private mutating func placeRocks() {
        var dice = MapDice(seed: seed, for: "rocks")
        for _ in 0..<420 {
            let spot = PagePoint(x: dice.between(0, MapPage.width), y: dice.between(90, height + 20))
            if heath(spot.x, spot.y) > 0.35 || shore.distance(spot, reach: 40) < 40 { putRock(at: spot, &dice) }
        }
    }

    @discardableResult private mutating func putRock(at spot: PagePoint, _ dice: inout MapDice) -> Bool {
        let drawing = dice.pick(Self.rockDrawings)
        let near = (0.8 + 0.4 * spot.y / height) * dice.between(0.85, 1.15)
        let width = MapDrawing.all[drawing].drawn * 1.6 * near
        return putDown(SceneryPiece(drawing, x: spot.x, y: spot.y, width: width, isFlipped: dice.isHeads()))
    }

    private mutating func placeReedsAndHeather() {
        var dice = MapDice(seed: seed, for: "ground")
        let shores = banks(&dice)
        if !shores.isEmpty {
            for _ in 0..<90 {
                let bank = dice.pick(shores), drawing = dice.pick(Self.reedDrawings)
                if woods(bank.x, bank.y) >= 0.55 { continue }
                let x = bank.x + dice.between(-6, 6), y = bank.y + dice.between(3, 9)
                let width = MapDrawing.all[drawing].drawn * 1.35 * dice.between(0.8, 1.1)
                _ = putDown(SceneryPiece(drawing, x: x, y: y, width: width, isFlipped: dice.isHeads()))
            }
        }
        for _ in 0..<240 {
            let spot = PagePoint(x: dice.between(0, MapPage.width), y: dice.between(60, height + 20))
            if heath(spot.x, spot.y) >= 0.5 { putHeather(at: spot, &dice) }
        }
    }

    /// Where reeds can stand: along every shore, but not where one water runs into another.
    private func banks(_ dice: inout MapDice) -> [PagePoint] {
        var banks: [PagePoint] = []
        for (place, water) in country.water.enumerated() {
            for index in water.shape.indices.dropFirst().dropLast() {
                var bank = water.shape[index]
                if water.kind == .river {
                    let side = water.width(at: index) / 2 + 9
                    bank = PagePoint(x: bank.x + (dice.isHeads() ? -side : side), y: bank.y)
                }
                guard 0 < bank.x, bank.x < MapPage.width, 0 < bank.y, bank.y < height else { continue }
                let isDeep = country.water.enumerated().contains { $0.offset != place && $0.element.holds(bank) }
                if !isDeep { banks.append(bank) }
            }
        }
        return banks
    }

    @discardableResult private mutating func putHeather(at spot: PagePoint, _ dice: inout MapDice) -> Bool {
        let drawing = dice.pick(Self.heatherDrawings)
        let width = MapDrawing.all[drawing].drawn * dice.between(1.1, 1.5)
        return putDown(SceneryPiece(drawing, x: spot.x, y: spot.y, width: width, isFlipped: dice.isHeads()), gap: 3)
    }

    /// Nowhere on the page is left as bare paper.
    private mutating func fillEmptyGround() {
        var dice = MapDice(seed: seed, for: "fill")
        let side = Self.emptySquare
        for _ in 0..<12 {
            let bare = emptySquares()
            if bare.isEmpty { return }
            for corner in bare {
                for _ in 0..<40 {
                    let x = dice.between(max(10, corner.x + 15), min(MapPage.width - 10, corner.x + side - 15))
                    let y = dice.between(corner.y + 35, min(height - 6, corner.y + side - 10))
                    let spot = PagePoint(x: x, y: y), draw = dice.throwOne()
                    let isFilled: Bool
                    if draw < 0.5 {
                        isFilled = plant(dice.pick(Self.anyTrees), at: spot, &dice)
                    } else if draw < 0.8 {
                        isFilled = putRock(at: spot, &dice)
                    } else {
                        isFilled = putHeather(at: spot, &dice)
                    }
                    if isFilled { break }
                }
            }
        }
    }

    static let emptySquare = 200.0

    /// The corners of squares, looked for every 25 units, that hold the middle of no piece and hardly any water.
    func emptySquares() -> [PagePoint] {
        var middles = (country.standing + country.heather).map(\.box.middle)
        for water in country.water {
            guard water.kind == .lake else {
                middles += water.shape
                continue
            }
            let box = PageBox(water.shape)
            for x in stride(from: box.left, to: box.right, by: 30) {
                for y in stride(from: box.top, to: box.bottom, by: 30) {
                    let point = PagePoint(x: x, y: y)
                    if MapGeometry.isInside(point, water.shape) { middles.append(point) }
                }
            }
        }
        let near = MapNear(middles, height: height), side = Self.emptySquare
        var empty: [PagePoint] = []
        for x in stride(from: 0, through: MapPage.width - side, by: 25) {
            for y in stride(from: 0, through: height - side, by: 25) {
                let square = PageBox(left: x, top: y, right: x + side, bottom: y + side)
                if !near.hasAny(in: square) { empty.append(PagePoint(x: x, y: y)) }
            }
        }
        return empty
    }
}
