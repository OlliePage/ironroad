import IronroadCore
import UIKit

/// The still pictures of one page of a run's map. The screen lays them over each other: the land, then the ink as far as
/// somebody has got, then the trees and rails that stand in front of the road.
struct InkedMapPictures: @unchecked Sendable {
    /// Parchment, water, road, bridges and rock. It has nothing clear in it.
    let land: CGImage
    /// The whole way in red, clear everywhere else. A new route has none: its road is drawn as it grows.
    let ink: CGImage?
    let over: CGImage
    let layout: InkedMapLayout
}

/// Draws a page of the map once and keeps it, because that is slow. It keeps the page before it too, while one fades into the
/// other.
actor InkedMapPainter {
    enum Failure: Error { case noRoom, noArt(String) }

    static let shared = InkedMapPainter()
    static let longestSide = 2_400.0

    private var kept: [(width: Int, pictures: InkedMapPictures)] = []
    /// How many pages have been drawn from nothing.
    private(set) var drawn = 0

    func pictures(for layout: InkedMapLayout, size: CGSize, scale: CGFloat) throws -> InkedMapPictures {
        let longest = max(size.width, size.height, 1)
        let dots = min(Double(scale), Self.longestSide / Double(longest))
        let width = max(1, Int((Double(size.width) * dots).rounded()))
        if let last = kept.last(where: { $0.width == width && $0.pictures.layout.looksTheSame(as: layout) }) {
            return InkedMapPictures(land: last.pictures.land, ink: last.pictures.ink, over: last.pictures.over, layout: layout)
        }
        let pictures = try InkedMapDrawing(layout, width: width).pictures()
        drawn += 1
        kept = Array(kept.suffix(1))
        kept.append((width: width, pictures: pictures))
        return pictures
    }
}

/// The art of the map: every piece is ink on nothing, cut from the painted world map by `tools/art/inked_map_art.py`.
enum InkedMapArt {
    static let parchment = "InkedMapParchment", shade = "InkedMapShade"

    /// `tree-isle` is `InkedMapTreeIsle`.
    static func name(of drawing: MapDrawing) -> String {
        "InkedMap" + drawing.name.split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
    }

    static func name(of peak: StandingPeak, isReached: Bool) -> String {
        name(of: MapDrawing.all[peak.rock.drawing]) + (isReached ? "Reached" : "Waiting")
    }

    static func picture(_ name: String) throws -> CGImage {
        guard let picture = UIImage(named: name)?.cgImage else { throw InkedMapPainter.Failure.noArt(name) }
        return picture
    }
}

/// One page being drawn. Its measures are the page's own, 1,000 units across with down as more. The strokes and their colours
/// were tried first in Python against the approved proof and the board `RunMap`.
private struct InkedMapDrawing {
    let layout: InkedMapLayout
    let width: Int
    let height: Int
    private let country: MapCountry
    private let page: CGRect

    init(_ layout: InkedMapLayout, width: Int) {
        self.layout = layout
        self.width = width
        height = max(1, Int((Double(width) * layout.page.height / 1_000).rounded()))
        country = layout.country
        page = CGRect(x: 0, y: 0, width: 1_000, height: layout.page.height)
    }

    func pictures() throws -> InkedMapPictures {
        let land = try InkedMapPen(width: width, height: height)
        let over = try InkedMapPen(width: width, height: height)
        try parchment(land)
        for heather in country.heather { try land.draw(heather, art: art(of: heather)) }
        feet(land)
        water(land)
        try shade(land)
        // A new route's road is where somebody has run, and it is drawn on the screen as it grows.
        if layout.isWhole { roads(land) }
        for bridge in country.bridges { deck(bridge, land) }
        if layout.ground == .water { dots(land) }
        try stand(land, over)
        for bridge in country.bridges { rail(bridge, isNear: true, over) }
        edges(land)
        edges(over)
        let ink = layout.isWhole ? try inked() : nil
        return InkedMapPictures(land: try land.picture(), ink: ink, over: try over.picture(), layout: layout)
    }

    private func art(of piece: SceneryPiece) -> String { InkedMapArt.name(of: MapDrawing.all[piece.drawing]) }

    // MARK: the ground

    /// Every page has its own part of the sheet, turned over or not. A page taller than the sheet has it again, upside down,
    /// so that there is no seam.
    private func parchment(_ pen: InkedMapPen) throws {
        var dice = InkedMapDice(layout.seed, "parchment")
        let sheet = 1_100.0, art = try InkedMapArt.picture(InkedMapArt.parchment)
        let left = dice.between(0, sheet - 1_000), isFlipped = dice.throwOne() < 0.5
        var top = -dice.between(0, max(0, sheet - layout.page.height))
        var isTurned = false
        while top < layout.page.height {
            let place = CGRect(x: -left, y: top, width: sheet, height: sheet)
            pen.draw(art, in: place, isFlipped: isFlipped, isTurned: isTurned)
            top += sheet
            isTurned.toggle()
        }
    }

    /// Short strokes running down from the feet of the mountains, which tie the rock to the ground.
    private func feet(_ pen: InkedMapPen) {
        var dice = InkedMapDice(layout.seed, "feet")
        for rock in country.mountains + country.peaks.map(\.rock) {
            for point in rock.wornFoot where dice.throwOne() < 0.72 {
                let out = (point.x - rock.foot.x) / rock.width, far = dice.between(3, 12) * (0.7 + rock.width / 400)
                let start = PagePoint(x: point.x + dice.between(-2, 2), y: point.y + dice.between(-5, 3))
                let end = PagePoint(x: start.x + far * (0.9 * out + 0.12), y: start.y + far * 0.62)
                pen.line([start, end], 0.8, .ink, dice.between(0.17, 0.43))
            }
        }
    }

    /// The shade each thing throws to its right.
    private func shade(_ pen: InkedMapPen) throws {
        let soft = try InkedMapArt.picture(InkedMapArt.shade)
        for piece in country.standing where piece.kind != .reeds && piece.kind != .island {
            let box = piece.box, isBig = piece.kind == .mountain
            let long = box.width * (isBig ? 0.62 : 0.75), high = box.width * (isBig ? 0.195 : 0.24)
            let across = box.middle.x + box.width * (isBig ? 0.14 : 0.22), down = box.bottom - high * (isBig ? 0.5 : 0.13)
            let place = CGRect(x: across - long, y: down - high, width: 2 * long, height: 2 * high)
            pen.draw(soft, in: place, alpha: isBig ? 0.26 : 0.3)
        }
    }

    // MARK: water

    /// Every shore first, then the rivers, then the lakes over them, so that a river runs into its lake with no line between.
    private func water(_ pen: InkedMapPen) {
        var dice = InkedMapDice(layout.seed, "water")
        let shapes = country.water.map { (water: $0, outline: $0.outline) }.filter { $0.outline.count > 2 }
        for shape in shapes {
            let bank = shape.outline.map { PagePoint(x: $0.x, y: $0.y - 3.5) }
            pen.line(bank, 7, .ink, 0.13, isClosed: true)
        }
        for shape in shapes {
            let shore = shape.outline
            for index in stride(from: 0, to: shore.count, by: 3) {
                let part = (0..<5).map { shore[(index + $0) % shore.count] }
                pen.line(part, dice.between(2, 4.2), .ink, dice.between(0.28, 0.62))
            }
        }
        for kind in [MapWater.Kind.river, .lake] {
            for shape in shapes where shape.water.kind == kind {
                pen.fill(shape.outline, .water)
                pen.inside(shape.outline) {
                    for (wide, alpha) in [(26.0, 0.10), (13.0, 0.16), (5.0, 0.26)] {
                        pen.line(shape.outline, wide, .shallow, alpha, isClosed: true)
                    }
                    if kind == .lake { lake(shape.outline, pen, &dice) }
                }
                if kind == .river { lanes(shape.water, pen, &dice) }
            }
        }
    }

    /// Darker towards the middle, and covered in small waves.
    private func lake(_ shore: [PagePoint], _ pen: InkedMapPen, _ dice: inout InkedMapDice) {
        let box = PageBox(around: shore), middle = box.middle
        for share in [0.8, 0.62, 0.44] {
            let deep = shore.map { PagePoint(x: middle.x + ($0.x - middle.x) * share, y: middle.y + ($0.y - middle.y) * share) }
            pen.fill(deep, .deep, 0.075)
        }
        for _ in 0..<Int(box.width * box.height / 70) {
            let x = dice.between(box.left, box.right), y = dice.between(box.top, box.bottom)
            let far = dice.between(4, 26), lift = dice.between(-0.9, 0.9), alpha = dice.between(0.15, 0.8)
            let wave = [PagePoint(x: x, y: y), PagePoint(x: x + far / 2, y: y + lift), PagePoint(x: x + far, y: y)]
            pen.line(wave, 0.9, .ink, alpha * 0.5)
            pen.line(wave.map { PagePoint(x: $0.x + 4, y: $0.y - 2) }, 0.9, .light, alpha * 0.48)
        }
    }

    /// Long strokes the way the water runs.
    private func lanes(_ river: MapWater, _ pen: InkedMapPen, _ dice: inout InkedMapDice) {
        for lane in [-0.36, -0.2, -0.05, 0.1, 0.24, 0.38] {
            var start = dice.below(6)
            while start < river.shape.count - 8 {
                let end = min(river.shape.count - 2, start + 4 + dice.below(12))
                let line = (start..<end).map { index in
                    river.shape[index].beside(river.shape[index + 1], lane * river.width(at: index))
                }
                pen.line(line, 0.8, .ink, dice.between(0.11, 0.36))
                start = end + 1 + dice.below(5)
            }
        }
    }

    // MARK: the road

    private func roads(_ pen: InkedMapPen) {
        var dice = InkedMapDice(layout.seed, "road")
        for road in layout.roads {
            pen.line(road.map { PagePoint(x: $0.x + 2, y: $0.y + 4.5) }, 20, .ink, 0.15)
        }
        for road in layout.roads { rims(road, pen, &dice) }
        // All the edges are down before any road, so where two meet there is no line across.
        for (number, road) in layout.roads.enumerated() { pen.road(road, half: 7.6, rough: 0.8, start: Double(number), .road) }
        for patch in layout.patches { pen.line(patch, 14, .road) }
        for road in layout.roads where road.count > 6 {
            for index in 2..<(road.count - 4) where dice.throwOne() < 0.5 {
                let off = dice.between(-5.6, 5.6), end = index + 1 + dice.below(3), isDark = dice.throwOne() < 0.65
                let rut = (index...end).map { road[$0].beside(road[min(road.count - 1, $0 + 1)], off) }
                pen.line(rut, dice.between(0.6, 1.1), isDark ? .ink : .light, dice.between(0.1, 0.33) * (isDark ? 1 : 1.6))
            }
        }
    }

    /// A broken line along each side, and the grass that grows by it.
    private func rims(_ road: [PagePoint], _ pen: InkedMapPen, _ dice: inout InkedMapDice) {
        guard road.count > 3 else { return }
        for side in [-1.0, 1] {
            for index in stride(from: 1, to: road.count - 2, by: 3) {
                let off = side * (8.1 + 0.7 * InkedMapPen.wander(index, 1 + side))
                let line = (index..<min(road.count - 1, index + 4)).map { road[$0].beside(road[$0 + 1], off) }
                pen.line(line, dice.between(1.6, 2.6), .ink, dice.between(0.2, 0.78))
            }
            for index in 1..<(road.count - 1) where dice.throwOne() < 0.3 {
                let foot = road[index].beside(road[index + 1], side * dice.between(9, 14))
                for blade in 0...dice.below(3) {
                    let x = foot.x + Double(blade) * 1.6
                    let tip = PagePoint(x: x + dice.between(-1.2, 1.2), y: foot.y - dice.between(2.5, 5))
                    pen.line([PagePoint(x: x, y: foot.y), tip], 0.7, .ink, dice.between(0.23, 0.55))
                }
            }
        }
    }

    /// On the lake the way is a row of dots.
    private func dots(_ pen: InkedMapPen) {
        for index in stride(from: 0, to: layout.way.points.count, by: 2) {
            pen.dot(layout.way.points[index], 1.7, .ink, 0.75)
        }
    }

    // MARK: ink

    /// Red, brushed on, with the paper showing through.
    private func inked() throws -> CGImage {
        let pen = try InkedMapPen(width: width, height: height)
        var dice = InkedMapDice(layout.seed, "ink")
        guard layout.ground != .water else {
            let way = layout.way.points
            for (wide, ink) in [(8.0, InkedMapPen.Ink.ink), (5.5, .red)] {
                for index in stride(from: 0, to: way.count - 1, by: 4) {
                    pen.line(Array(way[index...min(way.count - 1, index + 2)]), wide, ink, 0.9)
                }
            }
            return try pen.picture()
        }
        for (number, road) in layout.roads.enumerated() { pen.road(road, half: 6.9, rough: 1, start: Double(number) + 0.7, .red) }
        for patch in layout.patches { pen.line(patch, 13, .red) }
        for road in layout.roads where road.count > 12 {
            for index in 1..<(road.count - 10) {
                for _ in 0..<3 where dice.throwOne() < 0.42 {
                    let off = dice.between(-7.4, 7.4), end = index + 1 + dice.below(8)
                    let hair = (index...end).map { road[$0].beside(road[$0 + 1], off) }
                    let wide = dice.between(0.5, 1.7), alpha = dice.between(0.1, 0.45)
                    // Mostly it is thin at the edges, and in the middle it is as often thick.
                    if abs(off) > 5 || dice.throwOne() < 0.55 { pen.wipe(hair, wide, alpha) } else { pen.stain(hair, wide, .dried, alpha) }
                }
            }
        }
        return try pen.picture(alpha: 0.9)
    }

    // MARK: bridges

    /// Along the bridge from its start, across it towards the near side, and up from its deck.
    private func place(on bridge: MapBridge) -> (length: Double, at: (Double, Double, Double) -> PagePoint) {
        let length = max(1, bridge.start.distance(to: bridge.end))
        let along = PagePoint(x: (bridge.end.x - bridge.start.x) / length, y: (bridge.end.y - bridge.start.y) / length)
        var near = PagePoint(x: -along.y, y: along.x)
        if near.y < 0 || (near.y == 0 && near.x < 0) { near = PagePoint(x: -near.x, y: -near.y) }
        return (length, { far, off, up in
            let x = bridge.start.x + along.x * far + near.x * off
            return PagePoint(x: x, y: bridge.start.y + along.y * far + near.y * off - up)
        })
    }

    private func deck(_ bridge: MapBridge, _ pen: InkedMapPen) {
        let (length, at) = place(on: bridge)
        pen.fill([at(0, -9, 0), at(length, -9, 0), at(length, 9, 0), at(0, 9, 0)], .road)
        for plank in stride(from: 0, through: length, by: 3.6) { pen.line([at(plank, -8.6, 0), at(plank, 8.6, 0)], 0.8, .ink, 0.45) }
        pen.fill([at(0, 8, 0), at(length, 8, 0), at(length - 2, 9, -4), at(2, 9, -4)], .ink, 0.65)
        rail(bridge, isNear: false, pen)
    }

    private func rail(_ bridge: MapBridge, isNear: Bool, _ pen: InkedMapPen) {
        let (length, at) = place(on: bridge)
        let off = isNear ? 9.0 : -9, posts = max(3, Int((length / 13).rounded()))
        for post in 0...posts {
            let far = length * Double(post) / Double(posts)
            pen.line([at(far, off, 0), at(far, off, 9)], 1.3, .ink, 0.85)
        }
        pen.line([at(-1, off, 8.6), at(length + 1, off, 8.6)], 1.2, .ink, 0.85)
        pen.line([at(0, off, 4.4), at(length, off, 4.4)], 0.8, .ink, 0.65)
        pen.line([at(0, off, 0), at(length, off, 0)], 1.1, .ink, 0.85)
    }

    // MARK: what stands up

    /// The furthest first. Trees go on the sheet above the ink. A nearer rock hides them there, as it does on the land.
    private func stand(_ land: InkedMapPen, _ over: InkedMapPen) throws {
        let peaks = Dictionary(country.peaks.map { ($0.rock, $0) }, uniquingKeysWith: { first, _ in first })
        for piece in country.standing {
            if let peak = peaks[piece] {
                let name = InkedMapArt.name(of: peak, isReached: false)
                try land.draw(piece, art: name)
                try over.draw(piece, art: name, isErased: true)
                continue
            }
            // Further up the page is further away, and paler.
            let pale = 0.02 + 0.22 * max(0, 1 - piece.foot.y / layout.page.height)
            if piece.kind == .tree || piece.kind == .clump {
                try over.draw(piece, art: art(of: piece), pale: pale)
            } else {
                try land.draw(piece, art: art(of: piece), pale: pale)
                try over.draw(piece, art: art(of: piece), isErased: true)
            }
        }
    }

    /// Old paper is darker towards its edges.
    private func edges(_ pen: InkedMapPen) {
        let reach = 125.0
        pen.darken(from: CGPoint(x: 0, y: 0), to: CGPoint(x: reach, y: 0), in: page)
        pen.darken(from: CGPoint(x: page.maxX, y: 0), to: CGPoint(x: page.maxX - reach, y: 0), in: page)
        pen.darken(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 0, y: reach), in: page)
        pen.darken(from: CGPoint(x: 0, y: page.maxY), to: CGPoint(x: 0, y: page.maxY - reach), in: page)
    }
}

/// A sheet and a pen that measures in the page's units.
private final class InkedMapPen {
    enum Ink {
        case ink, paper, road, light, water, shallow, deep, red, dried, edge

        private var parts: (Double, Double, Double) {
            switch self {
            case .ink: (62, 38, 20)
            case .paper: (196, 168, 124)
            case .road: (213, 185, 141)
            case .light: (244, 228, 192)
            case .water: (199, 175, 134)
            case .shallow: (236, 217, 178)
            case .deep: (128, 100, 70)
            case .red: (166, 56, 37)
            case .dried: (104, 30, 18)
            case .edge: (92, 58, 30)
            }
        }

        func colour(_ alpha: Double) -> CGColor {
            let (red, green, blue) = parts
            return CGColor(srgbRed: red / 255, green: green / 255, blue: blue / 255, alpha: alpha)
        }
    }

    private let context: CGContext
    private let page: CGRect
    private var art: [String: CGImage] = [:]

    init(width: Int, height: Int) throws {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw InkedMapPainter.Failure.noRoom }
        let unit = Double(width) / 1_000
        // Down is more, as on the page.
        context.translateBy(x: 0, y: Double(height))
        context.scaleBy(x: unit, y: -unit)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.interpolationQuality = .high
        self.context = context
        page = CGRect(x: 0, y: 0, width: 1_000, height: Double(height) / unit)
    }

    func picture(alpha: Double = 1) throws -> CGImage {
        if alpha < 1 {
            context.setBlendMode(.destinationIn)
            context.setFillColor(Ink.ink.colour(alpha))
            context.fill(page.insetBy(dx: -2, dy: -2))
            context.setBlendMode(.normal)
        }
        guard let picture = context.makeImage() else { throw InkedMapPainter.Failure.noRoom }
        return picture
    }

    /// How a steady hand strays along a line, between about -1 and 1.
    static func wander(_ index: Int, _ start: Double) -> Double {
        0.55 * sin(Double(index) * 0.55 + start) + 0.35 * sin(Double(index) * 0.23 + 2 * start)
    }

    // MARK: strokes

    func line(_ points: [PagePoint], _ wide: Double, _ ink: Ink, _ alpha: Double = 1, isClosed: Bool = false) {
        guard points.count > 1 else { return }
        context.beginPath()
        context.addLines(between: points.map(\.spot))
        if isClosed { context.closePath() }
        context.setLineWidth(wide)
        context.setStrokeColor(ink.colour(alpha))
        context.strokePath()
    }

    func fill(_ shape: [PagePoint], _ ink: Ink, _ alpha: Double = 1) {
        context.beginPath()
        context.addLines(between: shape.map(\.spot))
        context.closePath()
        context.setFillColor(ink.colour(alpha))
        context.fillPath(using: .winding)
    }

    func dot(_ point: PagePoint, _ radius: Double, _ ink: Ink, _ alpha: Double = 1) {
        context.setFillColor(ink.colour(alpha))
        context.fillEllipse(in: CGRect(x: point.x - radius, y: point.y - radius, width: 2 * radius, height: 2 * radius))
    }

    /// A road whose edges waver a little: a row of rounds, one at each point.
    func road(_ points: [PagePoint], half: Double, rough: Double, start: Double, _ ink: Ink) {
        let path = CGMutablePath()
        for (index, point) in points.enumerated() {
            let radius = half + rough * Self.wander(index, start)
            path.addEllipse(in: CGRect(x: point.x - radius, y: point.y - radius, width: 2 * radius, height: 2 * radius))
        }
        context.addPath(path)
        context.setFillColor(ink.colour(1))
        context.fillPath(using: .winding)
        line(points, 2 * half - 1, ink)
    }

    /// Takes ink off again.
    func wipe(_ points: [PagePoint], _ wide: Double, _ alpha: Double) {
        context.setBlendMode(.destinationOut)
        line(points, wide, .ink, alpha)
        context.setBlendMode(.normal)
    }

    /// Colours only what is there already.
    func stain(_ points: [PagePoint], _ wide: Double, _ ink: Ink, _ alpha: Double) {
        context.setBlendMode(.sourceAtop)
        line(points, wide, ink, alpha)
        context.setBlendMode(.normal)
    }

    func inside(_ shape: [PagePoint], _ work: () -> Void) {
        context.saveGState()
        context.beginPath()
        context.addLines(between: shape.map(\.spot))
        context.closePath()
        context.clip(using: .winding)
        work()
        context.restoreGState()
    }

    func darken(from start: CGPoint, to end: CGPoint, in page: CGRect) {
        // The square of the distance left, in five steps.
        let shades = [0.42, 0.236, 0.105, 0.026, 0].map { Ink.edge.colour($0) }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let fade = CGGradient(colorsSpace: space, colors: shades as CFArray, locations: [0, 0.25, 0.5, 0.75, 1]) else { return }
        context.saveGState()
        context.setBlendMode(.sourceAtop)
        context.clip(to: page)
        context.drawLinearGradient(fade, start: start, end: end, options: [])
        context.restoreGState()
    }

    // MARK: pictures

    func draw(_ piece: SceneryPiece, art name: String, pale: Double = 0, isErased: Bool = false) throws {
        let picture = try art[name] ?? InkedMapArt.picture(name)
        art[name] = picture
        let frame = piece.frame
        let place = CGRect(x: frame.left, y: frame.top, width: frame.width, height: frame.height)
        guard place.intersects(page) else { return }
        context.saveGState()
        defer { context.restoreGState() }
        if isErased { context.setBlendMode(.destinationOut) }
        guard pale > 0 else {
            draw(picture, in: place, isFlipped: piece.isFlipped)
            return
        }
        context.beginTransparencyLayer(in: place, auxiliaryInfo: nil)
        draw(picture, in: place, isFlipped: piece.isFlipped)
        context.setBlendMode(.sourceAtop)
        context.setFillColor(Ink.paper.colour(pale))
        context.fill(place)
        context.endTransparencyLayer()
    }

    func draw(_ picture: CGImage, in place: CGRect, isFlipped: Bool = false, isTurned: Bool = false, alpha: Double = 1) {
        context.saveGState()
        context.setAlpha(alpha)
        context.translateBy(x: place.midX, y: place.midY)
        // Core Graphics counts a picture's rows up from the bottom.
        context.scaleBy(x: isFlipped ? -1 : 1, y: isTurned ? 1 : -1)
        context.draw(picture, in: CGRect(x: -place.width / 2, y: -place.height / 2, width: place.width, height: place.height))
        context.restoreGState()
    }
}

/// The dice of one kind of stroke, so that the same run is drawn the same way every time.
private struct InkedMapDice {
    private var stream: SeededStream

    init(_ seed: UInt64, _ work: String) { stream = SeededStream(seed: seed, name: "inked-map-pen/" + work) }

    mutating func throwOne() -> Double { stream.nextUnit() }
    mutating func between(_ low: Double, _ high: Double) -> Double { low + (high - low) * stream.nextUnit() }
    mutating func below(_ count: Int) -> Int { Int(stream.next() % UInt64(max(1, count))) }
}

private extension PagePoint {
    var spot: CGPoint { CGPoint(x: x, y: y) }

    /// The place this far to one side of here, on a line that goes from here to the next point.
    func beside(_ next: PagePoint, _ off: Double) -> PagePoint {
        let length = max(0.001, distance(to: next))
        return PagePoint(x: x - (next.y - y) / length * off, y: y + (next.x - x) / length * off)
    }
}

private extension PageBox {
    init(around points: [PagePoint]) {
        let across = points.map(\.x), down = points.map(\.y)
        self.init(left: across.min() ?? 0, top: down.min() ?? 0, right: across.max() ?? 0, bottom: down.max() ?? 0)
    }
}
