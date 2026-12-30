import IronroadCore
import SwiftUI

/// While paused: a slower or a faster ghost, or another one altogether.
struct TrainGhostControls: View {
    /// Nil with nobody.
    let ghost: Ghost?
    var kit = JourneyKit.running
    /// Those there are: last time, the usual and the best.
    let offers: [GhostOffer]
    /// On a wide iPad.
    var isLarge = false
    /// In the panel over an iPad's map, which is wider (board `PadRunGhost`).
    var isOnMap = false
    let step: (_ isFaster: Bool) -> Void
    let choose: (GhostOffer) -> Void
    let stayAhead: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button(RaceWords.slower) { step(false) }
                    .buttonStyle(TrainQuietButtonStyle(width: button.width, height: button.height, text: button.text)).accessibilityIdentifier("train.run.slower")
                // A small iPad has little room between the figures and the zones.
                ViewThatFits(in: .horizontal) {
                    if isOnMap { pace(beside: 42, size: sizes.pad + 4) }
                    pace(beside: isLarge ? 42 : 34, size: isLarge ? sizes.pad : sizes.phone)
                    pace(beside: 34, size: sizes.phone)
                    pace(beside: nil, size: sizes.phone)
                }
                .frame(maxWidth: .infinity)
                Button(RaceWords.faster) { step(true) }
                    .buttonStyle(TrainQuietButtonStyle(width: button.width, height: button.height, text: button.text)).accessibilityIdentifier("train.run.faster")
            }
            HStack(spacing: 0) {
                ForEach(offers.filter { [.lastTime, .usual, .best].contains($0.row) }) { offer in
                    part(word(offer.row), isChosen: isChosen(offer.row)) { choose(offer) }
                        .accessibilityIdentifier("train.run.ghost.\(offer.row)")
                }
                part(RaceWords.justAhead, isChosen: ghost?.kind == .justAhead, act: stayAhead).accessibilityIdentifier("train.run.ghost.justAhead")
            }
            .modifier(TrainPartsFrame(height: isLarge ? 60 : 46))
        }
    }

    private var button: (width: CGFloat, height: CGFloat, text: CGFloat) {
        isOnMap ? (124, 66, 26) : isLarge ? (104, 70, 25) : (92, 54, 22)
    }

    /// On one line, whatever it says.
    private func pace(beside picture: CGFloat?, size: CGFloat) -> some View {
        HStack(spacing: 8) {
            if ghost != nil, let picture { GhostTile(figure: kit.figure, side: picture) }
            Text(verbatim: words).font(IronroadStyle.gameFont(size: size)).foregroundStyle(JourneyScene.ghostName)
                .lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityIdentifier("train.run.ghost-pace")
        }
    }

    /// As the boards have them, by how long the unit is.
    private var sizes: (phone: CGFloat, pad: CGFloat) {
        switch kit.pace {
        case .perKilometre: (34, 40)
        case .kilometresPerHour: (30, 40)
        case .per500Metres, .per100Metres: (28, 33)
        }
    }

    private var words: String {
        guard let ghost else { return RaceWords.nobody }
        return ghost.kind == .justAhead ? RaceWords.withYou : kit.pace.words(ghost.secondsPerKilometre)
    }

    private func word(_ row: GhostOffer.Row) -> String {
        row == .usual ? RaceWords.usualShort : row == .best ? RaceWords.bestShort : RaceWords.lastTime
    }

    private func isChosen(_ row: GhostOffer.Row) -> Bool {
        switch ghost?.kind {
        case .lastTime: row == .lastTime
        case .usual: row == .usual
        case .best: row == .best
        default: false
        }
    }

    private func part(_ word: String, isChosen: Bool, act: @escaping () -> Void) -> some View {
        Button(word, action: act).buttonStyle(TrainPartStyle(isChosen: isChosen, text: isLarge ? 22 : 19))
    }
}

/// One choice of a few that share a row.
struct TrainPartStyle: ButtonStyle {
    let isChosen: Bool
    let text: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(IronroadStyle.gameFont(size: text))
            .foregroundStyle(isChosen ? IronroadStyle.figure : IronroadStyle.cream)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { RoundedRectangle(cornerRadius: 7).fill(isChosen ? IronroadStyle.phoneSelectedTile : .clear) }
            .brightness(configuration.isPressed ? 0.08 : 0)
            .contentShape(Rectangle())
    }
}

/// The same with no gold and no edge.
private struct FaintPartStyle: ButtonStyle {
    let isChosen: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(IronroadStyle.gameFont(size: 23))
            .foregroundStyle(IronroadStyle.cream)
            .opacity(isChosen ? 1 : 0.55)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { RoundedRectangle(cornerRadius: 7).fill(IronroadStyle.cream.opacity(isChosen ? 0.17 : 0)) }
            .brightness(configuration.isPressed ? 0.08 : 0)
            .contentShape(Rectangle())
    }
}

struct TrainPartsFrame: ViewModifier {
    let height: CGFloat

    func body(content: Content) -> some View {
        content.padding(2).frame(height: height)
            .background { RoundedRectangle(cornerRadius: 9).fill(Color(hex: 0x0E0C08)).strokeBorder(TrainPalette.quietEdge) }
    }
}

/// A ghost's head and shoulders, beside its pace.
private struct GhostTile: View {
    let figure: JourneyKit.Figure
    let side: CGFloat
    /// Where it begins in the picture, and how many of the picture's pixels are across it. A runner and a rider are as large as
    /// they are drawn, with air over the head and both hands whole.
    private var part: (x: CGFloat, y: CGFloat, across: CGFloat) {
        switch figure {
        case .runner: (39 - side / 2, -2, side)
        case .walker: (37 - side / 2, -2, side)
        case .boat: (54, 12, 30)
        case .bicycle: (37 - side / 2, -2, side)
        }
    }

    var body: some View {
        let (x, y, across) = part, scale = side / across
        Color(hex: 0x26303A)
            .overlay(alignment: .topLeading) {
                GhostFigure(figure: figure, brightness: 0.72, scale: scale).offset(x: -x * scale, y: -y * scale)
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

/// One drawing of whoever is on foot, the boat or the rider, in the ghost's colour.
struct GhostFigure: View {
    var figure = JourneyKit.Figure.runner
    var brightness: Float = 1
    /// Points to one pixel of the art.
    var scale: CGFloat = 1
    @Environment(\.ownBody) private var ownBody

    var body: some View {
        let size = CGSize(width: figure.size.width, height: figure.size.height)
        WardrobeFigures(poses: [figure.strip]) { dressed in
            Canvas { context, _ in
                context.addFilter(.colorMatrix(.lit(red: 1.755 * brightness, green: 1.86 * brightness, blue: 1.946 * brightness)))
                let own = dressed[figure.strip] ?? OwnBodyArt.shipped.figure(figure.strip, of: ownBody)
                context.draw(own.image(0), in: own.box(CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale)))
            }
            .frame(width: size.width * scale, height: size.height * scale)
            .clipped()
        }
    }
}

/// The road, the map where there is one, or the figures alone.
struct TrainRunViewSwitch: View {
    @Binding var showsRoad: Bool
    var ground = JourneyKit.Ground.road
    /// On a wide iPad it is larger, and faint so that the clock stands out.
    var isFaint = false
    @Environment(RunDesk.self) private var desk: RunDesk?

    var body: some View {
        HStack(spacing: 0) {
            part(isChosen: showsRoad && desk?.view != .map, id: "train.run.show-road", choose: { showsRoad = true }) { JourneyMark(ground: ground) }
            if let desk { part(isChosen: desk.view == .map, id: "train.view.map", choose: { desk.view = .map }) { MapMark() } }
            part(isChosen: !showsRoad, id: "train.run.show-figures", choose: { showsRoad = false }) { Text(verbatim: "12") }
        }
        .padding(2)
        .frame(height: isFaint ? 52 : 42)
        .background {
            RoundedRectangle(cornerRadius: isFaint ? 9 : 8).fill(IronroadStyle.background.opacity(isFaint ? 0.69 : 0.85))
                .strokeBorder(isFaint ? .clear : TrainPalette.quietEdge)
        }
    }

    @ViewBuilder
    private func part(isChosen: Bool, id: String, choose: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        let button = Button(action: choose, label: label).frame(width: isFaint ? 66 : 46).accessibilityIdentifier(id)
        if isFaint {
            button.buttonStyle(FaintPartStyle(isChosen: isChosen))
        } else {
            button.buttonStyle(TrainPartStyle(isChosen: isChosen, text: 20))
        }
    }
}

/// For a button that opens the road, or the river.
struct JourneyMark: View {
    let ground: JourneyKit.Ground

    var body: some View {
        if ground == .road { RoadMark() } else { WavesMark() }
    }
}

/// A folded map with a way on it.
struct MapMark: View {
    var body: some View {
        Canvas { context, _ in
            let sheet = Path { path in
                path.addLines([CGPoint(x: 2, y: 4), CGPoint(x: 8.5, y: 2), CGPoint(x: 15.5, y: 5), CGPoint(x: 22, y: 3), CGPoint(x: 22, y: 16),
                               CGPoint(x: 15.5, y: 18), CGPoint(x: 8.5, y: 15), CGPoint(x: 2, y: 17)])
                path.closeSubpath()
            }
            context.stroke(sheet, with: .color(IronroadStyle.cream), style: StrokeStyle(lineWidth: 2.2, lineJoin: .round))
            let way = [CGPoint(x: 6, y: 12), CGPoint(x: 10, y: 8.5), CGPoint(x: 13.5, y: 11), CGPoint(x: 18, y: 7)]
            context.stroke(Path { $0.addLines(way) }, with: .color(IronroadStyle.figure), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 24, height: 20)
    }
}

/// Two waves.
struct WavesMark: View {
    var body: some View {
        Canvas { context, _ in
            for (y, colour) in [(6.0, IronroadStyle.cream), (15, IronroadStyle.figure)] {
                context.stroke(Path { wave in
                    wave.move(to: CGPoint(x: 1, y: y))
                    wave.addCurve(to: CGPoint(x: 12, y: y), control1: CGPoint(x: 5, y: y - 5), control2: CGPoint(x: 8, y: y - 5))
                    wave.addCurve(to: CGPoint(x: 23, y: y), control1: CGPoint(x: 16, y: y + 5), control2: CGPoint(x: 19, y: y + 5))
                }, with: .color(colour), lineWidth: 3)
            }
        }
        .frame(width: 24, height: 20)
    }
}

/// A road between its two edges.
struct RoadMark: View {
    var body: some View {
        Canvas { context, _ in
            for (top, foot) in [(8.0, 2.0), (16, 22)] {
                context.stroke(Path { $0.addLines([CGPoint(x: top, y: 1), CGPoint(x: foot, y: 19)]) }, with: .color(IronroadStyle.cream), lineWidth: 2.5)
            }
            context.stroke(Path { $0.addLines([CGPoint(x: 12, y: 1), CGPoint(x: 12, y: 19)]) }, with: .color(IronroadStyle.figure),
                           style: StrokeStyle(lineWidth: 2.5, dash: [4, 3]))
        }
        .frame(width: 24, height: 20)
    }
}
