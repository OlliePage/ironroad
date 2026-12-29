import IronroadCore
import SwiftUI

enum RouteChartInk {
    static let ink = Color(hex: 0x30190D), paper = Color(hex: 0xF6E6C4), sheet = Color(hex: 0xC9A878), road = Color(hex: 0xD5B98D)
    static let red = Color(hex: 0xA63825), dried = Color(hex: 0x5A140C), seal = Color(hex: 0x823B29)
}

/// Everything on the page but the marks: the paper, the road and how much of it is walked, the short cuts, the way being looked
/// at, and the names. The lines are drawn for the part of the page that is on the screen, so they are sharp however close it is.
struct RouteChartPicture: View {
    let page: RouteChartPage
    let isPainted: Bool
    let chart: RouteChart
    let window: RouteChartWindow
    /// The way on that is being looked at.
    let asked: RouteChart.Way?
    /// The short cut that is.
    let gate: String?

    var body: some View {
        ZStack {
            laid(Image(isPainted ? "WorldMapParchment" : InkedMapArt.parchment))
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
            Canvas { context, _ in names(context) }
        }
    }

    /// Paper of another shape than the page is cut to it, never stretched.
    private func laid(_ picture: Image) -> some View {
        let middle = window.spot(PagePoint(x: 500, y: page.height / 2))
        return picture.resizable().interpolation(.high).scaledToFill()
            .frame(width: 1_000 * window.unit, height: page.height * window.unit)
            .clipped()
            .position(x: middle.x, y: middle.y)
    }

    private func path(_ legs: [RouteGraph.Leg], from entry: [PagePoint] = []) -> Path {
        Path { path in
            for line in [entry] + legs.compactMap({ page.lines[$0.id] }) { path.addLines(line.map { CGPoint(x: $0.x, y: $0.y) }) }
        }
    }

    private func roads(_ context: GraphicsContext) {
        func line(_ width: Double) -> StrokeStyle { StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) }
        if !isPainted {
            let all = path(chart.legs.filter { $0.gate == nil }, from: page.entry)
            context.stroke(all, with: .color(RouteChartInk.ink), style: line(18))
            context.stroke(all, with: .color(RouteChartInk.road), style: line(14.5))
        }
        // The painted road is narrower than a drawn one.
        let wide = isPainted ? 7.0 : 13
        // What is closed behind them has dried to the colour of the ink.
        let isClosed = Dictionary(grouping: chart.walked.filter { $0.gate == nil }) { leg in chart.graph.place(leg.from).map(chart.isClosed) ?? false }
        let closed = isClosed[true] ?? []
        context.stroke(path(closed, from: page.entry), with: .color(RouteChartInk.dried.opacity(0.4)), style: line(wide))
        let walked = path(isClosed[false] ?? [], from: closed.isEmpty ? page.entry : [])
        context.stroke(walked, with: .color(RouteChartInk.dried.opacity(0.5)), style: line(wide + 3))
        context.stroke(walked, with: .color(RouteChartInk.red.opacity(0.88)), style: line(wide))
    }

    /// A faded path in dashes, with a lock on it, until there is the level for it. Then it is a path like any other, and the lock
    /// hangs open.
    private func shortcuts(_ context: GraphicsContext) {
        for leg in chart.legs {
            guard let gate = leg.gate, let foot = page.locks[leg.id] else { continue }
            let mark = chart.mark(of: leg), way = path([leg])
            func style(_ width: Double) -> StrokeStyle { StrokeStyle(lineWidth: width, lineCap: .round, dash: mark == .locked ? [14, 16] : []) }
            context.stroke(way, with: .color(RouteChartInk.ink.opacity(0.55)), style: style(9))
            context.stroke(way, with: .color(mark == .walked ? RouteChartInk.red : RouteChartInk.paper), style: style(6))
            let box = CGRect(x: foot.x - 19, y: foot.y - 19, width: 38, height: 38), isAsked = leg.id == self.gate
            context.fill(Path(ellipseIn: box), with: .color(RouteChartInk.paper))
            context.stroke(Path(ellipseIn: box), with: .color(isAsked ? RouteChartInk.seal : RouteChartInk.ink), lineWidth: isAsked ? 5 : 3)
            context.fill((gate.isOpen ? RouteGlyph.unlocked : .lock).path(in: box.insetBy(dx: 8, dy: 8)), with: .color(RouteChartInk.ink))
        }
    }

    /// Each name in the room kept for it, on the side of its place, with paper round the letters. A long one is set smaller.
    private func names(_ context: GraphicsContext) {
        let unit = window.unit
        func write(_ words: String, in room: PageBox, beside x: Double, at y: Double? = nil) {
            var line = Text(verbatim: words)
            for size in [40.0, 34, 28] {
                line = Text(verbatim: words).font(IronroadStyle.gameFont(size: size * unit))
                if context.resolve(line).measure(in: CGSize(width: 2_000, height: 200)).width <= room.width * unit * 1.04 { break }
            }
            let isAfter = x < room.left, rim = 1.5
            let spot = window.spot(PagePoint(x: isAfter ? room.left : room.right, y: y ?? room.middle.y))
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
            guard let room = page.names[place.id], let spot = page.spots[place.id] else { continue }
            write(place.name, in: room, beside: spot.x)
        }
        for leg in chart.legs where chart.isAhead(leg) {
            guard let gate = leg.gate, let room = page.names[leg.id], let lock = page.locks[leg.id] else { continue }
            for (index, line) in gate.lines.enumerated() {
                write(line, in: room, beside: lock.x, at: room.middle.y + RouteChartPage.lineHeight * (Double(index) - Double(gate.lines.count - 1) / 2))
            }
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
    /// How often whatever lives here has beaten them.
    var lost = 0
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
        .overlay(alignment: .topLeading) {
            if lost > 0 {
                HStack(spacing: 1) {
                    RouteGlyph.skull.fill(RouteChartInk.paper).frame(width: side * 0.4, height: side * 0.4)
                    IronroadStyle.numberText("\(lost)", size: side * 0.42).foregroundStyle(RouteChartInk.paper)
                }
                .fixedSize()
                .padding(.horizontal, side * 0.1).padding(.vertical, side * 0.04)
                .background(RouteChartInk.red, in: RoundedRectangle(cornerRadius: side * 0.12))
                .overlay(RoundedRectangle(cornerRadius: side * 0.12).stroke(RouteChartInk.paper, lineWidth: 1))
                .offset(x: -side * 0.42, y: -side * 0.42)
            }
        }
        .overlay(alignment: .bottomTrailing) { if hasPile { small(.sack).offset(x: side * 0.3, y: side * 0.3) } }
    }

    private func small(_ glyph: RouteGlyph) -> some View {
        glyph.fill(RouteChartInk.seal).frame(width: side * 0.34, height: side * 0.34)
            .padding(side * 0.07)
            .background(RouteChartInk.paper, in: Circle())
            .overlay(Circle().stroke(RouteChartInk.ink, lineWidth: 1))
    }
}
