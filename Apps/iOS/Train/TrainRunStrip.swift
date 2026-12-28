import IronroadCore
import SwiftUI

/// The whole run as a line, with you, your ghost and the levels on it.
struct TrainRunStrip: View {
    let strip: RunStrip

    var body: some View {
        GeometryReader { proxy in
            // The flag stands past the end of the line.
            line(width: proxy.size.width - 16)
        }
        .frame(height: 32)
        .containerIdentifier("train.run.strip")
    }

    private func line(width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Capsule().fill(Color(hex: 0x3A3122)).frame(width: width, height: 6).offset(y: 13)
            Capsule().fill(IronroadStyle.figure).frame(width: max(6, width * strip.you), height: 6).offset(y: 13)
            ForEach(strip.kilometres, id: \.self) { at in
                Color(hex: 0x5B4E36).frame(width: 2, height: 5).offset(x: width * at, y: 22)
            }
            if let ghost = strip.ghost {
                RoundedRectangle(cornerRadius: 2).fill(Color(hex: 0x9FB4C9)).frame(width: 4, height: 20).offset(x: width * ghost - 2, y: 6)
            }
            ForEach(strip.levels) { level in
                SkillIcon(skill: level.skill).frame(width: 24, height: 24).frame(width: 32, height: 32)
                    .background { Circle().fill(IronroadStyle.background) }
                    .overlay { Circle().strokeBorder(level.isPassed ? IronroadStyle.progress : TrainPalette.quietEdge, lineWidth: 2) }
                    .offset(x: width * level.at - 16)
            }
            // One too near another goes up when it is in front of you, and down when it is behind. None is moved along.
            ForEach(strip.places(width: width).reversed(), id: \.id) { place in
                if let medal = place.id {
                    MedalMark(medal: medal, isCoin: true, size: 17).frame(width: 17, height: 17).offset(x: place.x - 8.5, y: 7.5 + place.lift)
                }
            }
            if strip.hasFlag { RunFlag().frame(width: 18, height: 20).offset(x: width - 4) }
            Rectangle().fill(IronroadStyle.figure).frame(width: 12, height: 12).padding(3).background(IronroadStyle.background)
                .offset(x: width * strip.you - 9, y: 7)
        }
    }
}

private struct RunFlag: View {
    var body: some View {
        Canvas { context, _ in
            context.fill(Path(CGRect(x: 1.5, y: 1, width: 3, height: 18)), with: .color(IronroadStyle.cream))
            context.fill(Path { path in
                path.addLines([CGPoint(x: 4, y: 2), CGPoint(x: 16, y: 2), CGPoint(x: 12, y: 7), CGPoint(x: 16, y: 12), CGPoint(x: 4, y: 12)])
            }, with: .color(IronroadStyle.lagging))
        }
    }
}

/// How the race has gone: green above the ghost's line and amber below it.
struct TrainGapChart: View {
    let points: [GapPoint]
    let caption: String
    /// How far along its width the line has come: the part of the distance that is done.
    var reaches = 1.0
    /// Thin lines in their own metals. The scale is yours alone, and a medal beyond it waits at the edge.
    var medals: [MedalLine] = []

    private static let ghost = Color(hex: 0x9FB4C9)
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Canvas { context, size in draw(context, size) }.frame(minHeight: 60, maxHeight: 131)
            Text(verbatim: caption).font(IronroadStyle.gameFont(size: 17)).foregroundStyle(Self.ghost)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("train.run.chart.caption")
        }
        .containerIdentifier("train.run.chart")
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        let middle = size.height * 0.56, scale = GapChart.scale(points.map(\.value)), room = min(middle, size.height - middle) - 9
        let now = max(points.last?.raceSeconds ?? 0, 1), width = (size.width - 8) * min(max(reaches, 0.02), 1)
        func drawn(_ points: [GapPoint]) -> [CGPoint] {
            points.map { CGPoint(x: $0.raceSeconds / now * width, y: middle - min(max($0.value / scale, -1), 1) * room) }
        }
        let places = drawn(points), others = medals.map { (medal: $0.medal, places: drawn($0.points)) }
        let line = Path { $0.addLines(places) }
        if let last = places.last {
            let area = Path { $0.addLines([CGPoint(x: 0, y: middle)] + places + [CGPoint(x: last.x, y: middle)]) }
            func half(_ box: CGRect, _ colour: Color, _ strength: Double) {
                var side = context
                side.clip(to: Path(box))
                side.fill(area, with: .color(colour.opacity(strength)))
                side.stroke(line, with: .color(colour), style: StrokeStyle(lineWidth: 4, lineJoin: .round))
            }
            half(CGRect(x: 0, y: 0, width: size.width, height: middle), IronroadStyle.progress, 0.28)
            half(CGRect(x: 0, y: middle, width: size.width, height: size.height - middle), IronroadStyle.lagging, 0.3)
        }
        for other in others {
            context.stroke(Path { $0.addLines(other.places) }, with: .color(other.medal.line.opacity(0.75)), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
        }
        context.stroke(Path { $0.addLines([CGPoint(x: 0, y: middle), CGPoint(x: size.width, y: middle)]) }, with: .color(Self.ghost),
                       style: StrokeStyle(lineWidth: 3, dash: [4, 5]))
        if let last = places.last {
            let box = CGRect(x: last.x - 7, y: last.y - 7, width: 14, height: 14)
            context.fill(Path(box), with: .color(IronroadStyle.background))
            context.fill(Path(box.insetBy(dx: 1, dy: 1)), with: .color(IronroadStyle.figure))
            func whole(_ points: CGFloat) -> CGFloat { (points * displayScale).rounded() / displayScale }
            let side = WholePixelImage.side(within: 17, grid: 17, displayScale: displayScale), left = min(last.x + 12, size.width - side)
            let half = Double(side / 2), ends = others.map { Double($0.places.last?.y ?? middle) }
            let heights = GapChart.apart(ends, by: 19, within: half...max(half, Double(size.height) - half))
            for (other, height) in zip(others, heights) {
                context.draw(Image(other.medal.coin).interpolation(.none), in: CGRect(x: whole(left), y: whole(CGFloat(height - half)), width: side, height: side))
            }
        }
    }
}
