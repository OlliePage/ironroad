import IronroadCore
import SwiftUI

/// The whole run as a line, with you, your ghost and the levels on it.
struct TrainRunStrip: View {
    let strip: RunStrip
    /// Across a wide iPad (board `PadRun`): larger, and with no mark at each kilometre.
    var isLarge = false

    /// Of its coins, half as large again as an iPhone's (board `MedalPad`).
    private static let largeSteps = MarkerStack.Steps(touching: 25.5, first: 19, each: 12)

    var body: some View {
        GeometryReader { proxy in
            // The flag stands past the end of the line.
            line(width: proxy.size.width - 16)
        }
        // A larger ring stands a little out of it, above and below.
        .frame(height: 32)
        .containerIdentifier("train.run.strip")
    }

    private func line(width: CGFloat) -> some View {
        let thick: CGFloat = isLarge ? 8 : 6, ring: CGFloat = isLarge ? 44 : 32, icon: CGFloat = isLarge ? 32 : 24
        let ghostly = isLarge ? CGSize(width: 12, height: 30) : CGSize(width: 9, height: 22), you: CGFloat = isLarge ? 16 : 12, coin: CGFloat = isLarge ? 25.5 : 17
        return ZStack(alignment: .topLeading) {
            Capsule().fill(Color(hex: 0x3A3122)).frame(width: width, height: thick).offset(y: 16 - thick / 2)
            Capsule().fill(IronroadStyle.figure).frame(width: max(thick, width * strip.you), height: thick).offset(y: 16 - thick / 2)
            ForEach(isLarge ? [] : strip.kilometres, id: \.self) { at in
                Color(hex: 0x5B4E36).frame(width: 2, height: 5).offset(x: width * at, y: 22)
            }
            ForEach(strip.levels) { level in
                SkillIcon(skill: level.skill).frame(width: icon, height: icon).frame(width: ring, height: ring)
                    .background { Circle().fill(IronroadStyle.background) }
                    .overlay { Circle().strokeBorder(level.isPassed ? IronroadStyle.progress : TrainPalette.quietEdge, lineWidth: isLarge ? 3 : 2) }
                    .offset(x: width * level.at - ring / 2, y: 16 - ring / 2)
            }
            // One too near another goes up when it is in front of you, and down when it is behind. None is moved along.
            ForEach(strip.places(width: width, by: isLarge ? Self.largeSteps : .strip).reversed(), id: \.id) { place in
                if let medal = place.id {
                    MedalMark(medal: medal, isCoin: true, size: coin).frame(width: coin, height: coin).offset(x: place.x - coin / 2, y: 16 - coin / 2 + place.lift)
                }
            }
            // Over the levels, which are wide enough to hide it, and taller than you, so that it shows when you are side by side.
            if let ghost = strip.ghost {
                Rectangle().fill(Color(hex: 0x9FB4C9)).frame(width: ghostly.width, height: ghostly.height).padding(3).background(IronroadStyle.background)
                    .offset(x: width * ghost - ghostly.width / 2 - 3, y: 13 - ghostly.height / 2)
                    .accessibilityIdentifier("train.run.strip.ghost")
            }
            if strip.hasFlag { RunFlag().frame(width: 18, height: 20).offset(x: width - 4) }
            Rectangle().fill(IronroadStyle.figure).frame(width: you, height: you).padding(3).background(IronroadStyle.background)
                .offset(x: width * strip.you - you / 2 - 3, y: 13 - you / 2)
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
    /// During road encounters the personal gap stays with its chart, apart from Rook’s.
    var personalGap: Double?

    private static let ghost = Color(hex: 0x9FB4C9)
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Canvas { context, size in draw(context, size) }.frame(minHeight: isLow ? 46 : 60, maxHeight: isLow ? 46 : 131)
            if let caption {
                HStack(spacing: 6) {
                    IronroadStyle.wordsText(caption, size: text).font(IronroadStyle.gameFont(size: text)).foregroundStyle(Self.ghost)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("train.run.chart.caption")
                    if let personalGap {
                        Spacer(minLength: 0)
                        IronroadStyle.numberText(RaceWords.gap(personalGap), size: 21)
                            .font(IronroadStyle.gameFont(size: 21))
                            .foregroundStyle(personalGap.rounded() < 0 ? IronroadStyle.lagging : IronroadStyle.progress)
                            .fixedSize()
                    }
                }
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
