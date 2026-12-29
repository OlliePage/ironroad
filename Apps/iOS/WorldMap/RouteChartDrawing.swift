import IronroadCore
import SwiftUI

/// A region's chart, ready to be shown.
struct RouteChartSheet: Sendable {
    let region: String
    let page: RouteChartPage
    /// Nil on the painted chart, which is a picture already, and where they could not be drawn. The roads are then lines.
    var pictures: InkedMapPictures?
    var isPainted = false
}

/// Lays and draws one region's chart off the main thread, and keeps it for as long as that region is the one looked at.
actor RouteChartPress {
    static let shared = RouteChartPress()

    private let painter = InkedMapPainter()
    private var land: RouteChartLand?

    func sheet(for chart: RouteChart, width: Double, scale: CGFloat) async -> RouteChartSheet {
        let land: RouteChartLand
        // A price said later is no reason to lay the country again.
        if let kept = self.land, kept.graph.id == chart.graph.id, kept.graph.places == chart.graph.places {
            land = kept
        } else {
            land = RouteChartLand(chart.graph)
            self.land = land
        }
        // Drawn larger than it is first shown, because it can be looked at closer.
        let size = CGSize(width: width * 1.5, height: width * 1.5 * land.page.height / 1_000)
        let pictures = try? await painter.pictures(for: land.layout(showing: Set(chart.legs.map(\.id))), size: size, scale: scale)
        return RouteChartSheet(region: chart.graph.id, page: land.page, pictures: pictures)
    }
}

enum RouteChartInk {
    static let ink = Color(hex: 0x30190D), paper = Color(hex: 0xF6E6C4), sheet = Color(hex: 0xC9A878), road = Color(hex: 0xD5B98D)
    static let red = Color(hex: 0xA63825), dried = Color(hex: 0x5A140C), seal = Color(hex: 0x823B29)
}

/// Everything on the page but the marks: the land, the way walked in red, the short cuts, the way being looked at, and the names.
/// The lines are drawn for the part of the page that is on the screen, so they are sharp however close it is.
struct RouteChartPicture: View {
    let sheet: RouteChartSheet
    let chart: RouteChart
    let window: RouteChartWindow
    /// The way on that is being looked at.
    let asked: RouteChart.Way?

    var body: some View {
        ZStack {
            if sheet.isPainted {
                laid(Image("WorldMapParchment"))
            } else if let pictures = sheet.pictures {
                laid(Image(decorative: pictures.land, scale: 1))
            } else {
                laid(Image("InkedMapParchment"))
            }
            Canvas { context, _ in
                let corner = window.spot(PagePoint(x: 0, y: 0))
                context.translateBy(x: corner.x, y: corner.y)
                context.scaleBy(x: window.unit, y: window.unit)
                roads(context)
                shortcuts(context)
                if let asked {
                    context.stroke(path(asked.legs), with: .color(RouteChartInk.seal), style: StrokeStyle(lineWidth: 7, lineCap: .round, dash: [0.1, 15]))
                }
            }
            if let pictures = sheet.pictures { laid(Image(decorative: pictures.over, scale: 1)) }
            Canvas { context, _ in names(context) }
        }
    }

    private func laid(_ picture: Image) -> some View {
        let middle = window.spot(PagePoint(x: 500, y: sheet.page.height / 2))
        return picture.resizable().interpolation(.high)
            .frame(width: 1_000 * window.unit, height: sheet.page.height * window.unit)
            .position(x: middle.x, y: middle.y)
    }

    private func path(_ legs: [RouteGraph.Leg], from entry: [PagePoint] = []) -> Path {
        Path { path in
            for line in [entry] + legs.compactMap({ sheet.page.lines[$0.id] }) { path.addLines(line.map { CGPoint(x: $0.x, y: $0.y) }) }
        }
    }

    private func roads(_ context: GraphicsContext) {
        func line(_ width: Double) -> StrokeStyle { StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) }
        let walked = path(chart.walked.filter { $0.gate == nil }, from: sheet.page.entry)
        if let ink = sheet.pictures?.ink {
            let page = CGRect(x: 0, y: 0, width: 1_000, height: sheet.page.height)
            context.drawLayer { layer in
                layer.clipToLayer { $0.stroke(walked, with: .color(.black), style: line(20)) }
                layer.draw(Image(decorative: ink, scale: 1).interpolation(.high), in: page)
            }
            return
        }
        if !sheet.isPainted {
            let all = path(chart.legs.filter { $0.gate == nil }, from: sheet.page.entry)
            context.stroke(all, with: .color(RouteChartInk.ink), style: line(18))
            context.stroke(all, with: .color(RouteChartInk.road), style: line(14.5))
        }
        // The painted road is narrower than a drawn one.
        let wide = sheet.isPainted ? 7.0 : 13
        context.stroke(walked, with: .color(RouteChartInk.dried.opacity(0.5)), style: line(wide + 3))
        context.stroke(walked, with: .color(RouteChartInk.red.opacity(0.88)), style: line(wide))
    }

    /// A faded path in dashes, with a lock on it, until there is the level for it. Then it is a path like any other.
    private func shortcuts(_ context: GraphicsContext) {
        for leg in chart.legs where leg.gate != nil {
            guard let line = sheet.page.lines[leg.id], line.count > 8 else { continue }
            let mark = chart.mark(of: leg), way = path([leg]), isLocked = mark == .locked
            func style(_ width: Double) -> StrokeStyle { StrokeStyle(lineWidth: width, lineCap: .round, dash: isLocked ? [14, 16] : []) }
            context.stroke(way, with: .color(RouteChartInk.ink.opacity(0.55)), style: style(9))
            context.stroke(way, with: .color(mark == .walked ? RouteChartInk.red : RouteChartInk.paper), style: style(6))
            if isLocked {
                let foot = line[line.count / 4], box = CGRect(x: foot.x - 19, y: foot.y - 19, width: 38, height: 38)
                context.fill(Path(ellipseIn: box), with: .color(RouteChartInk.paper))
                context.stroke(Path(ellipseIn: box), with: .color(RouteChartInk.ink), lineWidth: 3)
                context.fill(RouteGlyph.lock.path(in: box.insetBy(dx: 8, dy: 8)), with: .color(RouteChartInk.ink))
            }
        }
    }

    /// Each name in the room kept for it, on the side of its place, with paper round the letters. A long one is set smaller.
    private func names(_ context: GraphicsContext) {
        let unit = window.unit
        func write(_ words: String, in room: PageBox, beside x: Double) {
            var line = Text(verbatim: words)
            for size in [40.0, 34, 28] {
                line = Text(verbatim: words).font(IronroadStyle.gameFont(size: size * unit))
                if context.resolve(line).measure(in: CGSize(width: 2_000, height: 200)).width <= room.width * unit * 1.04 { break }
            }
            let isAfter = x < room.left, rim = 1.5
            let spot = window.spot(PagePoint(x: isAfter ? room.left : room.right, y: room.middle.y))
            let anchor = isAfter ? UnitPoint.leading : .trailing
            let edge = context.resolve(line.foregroundStyle(RouteChartInk.paper))
            for across in [-rim, 0, rim] {
                for down in [-rim, 0, rim] where across != 0 || down != 0 {
                    context.draw(edge, at: CGPoint(x: spot.x + across, y: spot.y + down), anchor: anchor)
                }
            }
            context.draw(line.foregroundStyle(RouteChartInk.ink), at: CGPoint(x: spot.x, y: spot.y), anchor: anchor)
        }
        for place in chart.places {
            guard let room = sheet.page.names[place.id], let spot = sheet.page.spots[place.id] else { continue }
            write(place.name, in: room, beside: spot.x)
        }
        for leg in chart.legs {
            guard let gate = leg.gate, chart.mark(of: leg) == .locked, let room = sheet.page.names[leg.id],
                  let line = sheet.page.lines[leg.id], line.count > 8 else { continue }
            write(gate.words, in: room, beside: line[line.count / 4].x)
        }
    }
}

/// One place: an outline while it is only seen, filled once reached, and with a bar when it has nothing left. The one somebody
/// stands on is a red seal with their own mark, the same as on the map of a run.
struct RouteChartMark: View {
    let place: RouteGraph.Place
    let mark: RouteChart.Mark
    let isHere: Bool
    var isAsked = false
    var isCamp = false
    var hasPile = false
    let side: Double

    var body: some View {
        let isFilled = isHere || mark != .seen
        ZStack {
            Circle().fill(isHere ? RouteChartInk.seal : isFilled ? RouteChartInk.ink : RouteChartInk.paper)
            Circle().strokeBorder(isFilled ? RouteChartInk.paper : RouteChartInk.ink, lineWidth: max(1, side / 16))
            if isHere {
                Rectangle().fill(IronroadStyle.background).frame(width: side * 0.44, height: side * 0.44)
                Rectangle().fill(IronroadStyle.figure).frame(width: side * 0.28, height: side * 0.28)
            } else if let glyph = RouteGlyph(place.kind) {
                glyph.fill(isFilled ? RouteChartInk.paper : RouteChartInk.ink).frame(width: side * 0.56, height: side * 0.56)
                if mark == .used {
                    Rectangle().fill(RouteChartInk.paper).frame(width: side * 0.5, height: max(1.5, side / 14)).offset(y: side * 0.36)
                }
            }
        }
        .frame(width: side, height: side)
        .overlay { if isAsked { Circle().stroke(RouteChartInk.seal, lineWidth: 2.5).padding(-4) } }
        .overlay(alignment: .topTrailing) { if isCamp { small(.flame).offset(x: side * 0.3, y: -side * 0.3) } }
        .overlay(alignment: .bottomTrailing) { if hasPile { small(.sack).offset(x: side * 0.3, y: side * 0.3) } }
    }

    private func small(_ glyph: RouteGlyph) -> some View {
        glyph.fill(RouteChartInk.seal).frame(width: side * 0.34, height: side * 0.34)
            .padding(side * 0.07)
            .background(RouteChartInk.paper, in: Circle())
            .overlay(Circle().stroke(RouteChartInk.ink, lineWidth: 1))
    }
}
