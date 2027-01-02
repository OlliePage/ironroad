import IronroadCore
import SwiftUI

/// The whole run as a line, with you, your ghost and the levels on it.
struct TrainRunStrip: View {
    let strip: RunStrip
    /// Across a wide iPad (board `PadRun`): larger, and with no mark at each kilometre.
    var isLarge = false

    var body: some View {
        GeometryReader { proxy in
            // The flag stands past the end of the line.
            line(width: max(0, proxy.size.width - 16))
        }
        .frame(height: 32)
        .containerIdentifier("train.run.strip")
    }

    /// The pins stay at the true distance. Only their pictures spread out, above
    /// the runners, so an exact tie still shows every level and medal.
    struct Badges {
        let pins: [Double], centres: [Double], side: Double

        init(_ strip: RunStrip, width: Double, large: Bool) {
            pins = (strip.levels.map(\.at) + strip.medals.map(\.at)).map { $0 * width }
            let room = max(0, width - (strip.hasFlag ? 6 : 0))
            let step = min(large ? 27.5 : 19, room / Double(max(1, pins.count)))
            side = max(0, step - 2)
            let bounds = side / 2...max(side / 2, room - side / 2)
            // Split the displacement evenly instead of pushing a bunch to one side.
            let right = GapChart.apart(pins, by: step, within: bounds)
            let left = GapChart.apart(pins.reversed().map { room - $0 }, by: step, within: bounds)
            centres = zip(right, left.reversed()).map { ($0 + room - $1) / 2 }
        }
    }

    private func line(width: CGFloat) -> some View {
        let badges = Badges(strip, width: width, large: isLarge)
        let plain = badges.pins.isEmpty
        let rail: CGFloat = plain ? 16 : (isLarge ? 29 : 25)
        let thick: CGFloat = isLarge ? 8 : 6
        let pad: CGFloat = plain ? 3 : 1
        let you: CGFloat = plain ? (isLarge ? 16 : 12) : (isLarge ? 12 : 9)
        let ghostHeight: CGFloat = plain ? (isLarge ? 30 : 22) : (isLarge ? 16 : 14)
        return ZStack(alignment: .topLeading) {
            Capsule().fill(Color(hex: 0x3A3122)).frame(width: width, height: thick).offset(y: rail - thick / 2)
            Capsule().fill(IronroadStyle.figure).frame(width: max(thick, width * strip.you), height: thick).offset(y: rail - thick / 2)
            ForEach(isLarge ? [] : strip.kilometres, id: \.self) { at in
                Color(hex: 0x5B4E36).frame(width: 2, height: plain ? 5 : 3).offset(x: width * at, y: rail + (plain ? 6 : 4))
            }
            pictures(badges, rail: rail)
            if let ghost = strip.ghost {
                Rectangle().fill(Color(hex: 0x9FB4C9)).frame(width: you * 0.75, height: ghostHeight).padding(pad).background(IronroadStyle.background)
                    .position(x: width * ghost, y: rail)
                    .accessibilityIdentifier("train.run.strip.ghost")
            }
            if strip.hasFlag { RunFlag().frame(width: 18, height: 20).offset(x: width - 4, y: rail - 16) }
            Rectangle().fill(IronroadStyle.figure).frame(width: you, height: you).padding(pad).background(IronroadStyle.background)
                .position(x: width * strip.you, y: rail)
        }
    }

    @ViewBuilder private func pictures(_ badges: Badges, rail: CGFloat) -> some View {
        let y: CGFloat = 8.5, side = CGFloat(badges.side)
        Path { path in
            for (centre, pin) in zip(badges.centres, badges.pins) {
                path.move(to: CGPoint(x: centre, y: y))
                path.addLine(to: CGPoint(x: pin, y: rail - 3))
            }
        }.stroke(TrainPalette.quietEdge, lineWidth: 1.5)
        ForEach(badges.pins.indices, id: \.self) { index in
            let x = badges.centres[index]
            if index < strip.levels.count {
                let level = strip.levels[index]
                SkillIcon(skill: level.skill).frame(width: side * 0.76, height: side * 0.76).frame(width: side, height: side)
                    .background { Circle().fill(IronroadStyle.background) }
                    .overlay { Circle().strokeBorder(level.isPassed ? IronroadStyle.progress : TrainPalette.quietEdge, lineWidth: isLarge ? 2 : 1.5) }
                    .position(x: x, y: y)
            } else {
                MedalMark(medal: strip.medals[index - strip.levels.count].medal, isCoin: true, size: side)
                    .position(x: x, y: y)
            }
        }
    }
}

/// How the race has gone: green above the ghost's line and amber below it.
struct TrainGapChart: View {
    let points: [GapPoint]
    /// None where there is no room for it.
    let caption: String?
    /// How far along its width the line has come: the part of the distance that is done.
    var reaches = 1.0
    /// Thin lines in their own metals. The scale is yours alone, and a medal beyond it waits at the edge.
    var medals: [MedalLine] = []
    /// Your own pace, in seconds a kilometre: held evenly it is a small wave.
    var isPace = false
    /// Of the caption: 17 on iPhone, and 20 across a wide iPad.
    var text: CGFloat = 17
    /// Under the skills. All of its height is for the side that you have been on.
    var isLow = false

    private static let ghost = Color(hex: 0x9FB4C9)
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Canvas { context, size in draw(context, size) }.frame(minHeight: isLow ? 46 : 60, maxHeight: isLow ? 46 : 131)
            if let caption {
                IronroadStyle.wordsText(caption, size: text).font(IronroadStyle.gameFont(size: text)).foregroundStyle(Self.ghost)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("train.run.chart.caption")
            }
        }
        .containerIdentifier("train.run.chart")
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        let least = isPace ? 120.0 : 20
        let most = max(points.map(\.value).max() ?? 0, 0), fewest = min(points.map(\.value).min() ?? 0, 0), tall = max(most - fewest, least)
        let middle: CGFloat = isLow ? 8 + (size.height - 16) * (most + (tall - most + fewest) / 2) / tall : size.height * 0.56
        let room: CGFloat = isLow ? size.height - 16 : min(middle, size.height - middle) - 9
        let scale = isLow ? tall : GapChart.scale(points.map(\.value), least: least)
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
