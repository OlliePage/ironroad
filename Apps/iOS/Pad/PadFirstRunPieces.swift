import SwiftUI

private struct FirstRunArrangementKey: EnvironmentKey {
    static let defaultValue = FirstRunArrangement.phone
}

extension EnvironmentValues {
    /// How the first run fills this window.
    var firstRunArrangement: FirstRunArrangement {
        get { self[FirstRunArrangementKey.self] }
        set { self[FirstRunArrangementKey.self] = newValue }
    }
}

/// What a screen hangs in the stone frame, behind anything it draws there itself.
struct FirstRunHanging {
    enum Picture: Equatable { case plain, gate(dim: Double, shade: Double), glow, road }
    var picture = Picture.plain
    var edge = IronroadStyle.phoneBronze
}

/// Where each screen's picture stands. Two screens are up at once while one
/// fades into the next, so each answers under its own name.
private struct FirstRunHangingKey: PreferenceKey {
    struct Hung { let hanging: FirstRunHanging; let place: Anchor<CGRect> }
    static var defaultValue: [FirstRunStep: Hung] { [:] }
    static func reduce(value: inout [FirstRunStep: Hung], nextValue: () -> [FirstRunStep: Hung]) {
        value.merge(nextValue()) { _, new in new }
    }
}

extension View {
    /// The stone, its picture and the outline round the window, drawn once
    /// behind every screen so that they stand still while the screens change.
    func firstRunStage(_ arrangement: FirstRunArrangement, step: FirstRunStep) -> some View {
        backgroundPreferenceValue(FirstRunHangingKey.self) { hangings in
            if arrangement.kind != .column, let shown = hangings[step] {
                GeometryReader { proxy in
                    FirstRunPadStage(arrangement: arrangement, hanging: shown.hanging, picture: proxy[shown.place])
                }
            }
        }
    }
}

/// One screen on an iPad: a picture, the words beside or under it, and the
/// foot with the main button. All three stay the same views whichever way the
/// window is turned.
struct FirstRunPadPage<Picture: View, Words: View, Foot: View>: View {
    let step: FirstRunStep
    var hanging = FirstRunHanging()
    /// Between the words and the foot, as drawn on a 13-inch iPad.
    var gap: CGFloat = 20
    var footShare = FirstRunArrangement.footShare
    @ViewBuilder let picture: (FirstRunCanvas) -> Picture
    @ViewBuilder let words: Words
    @ViewBuilder let foot: Foot
    @Environment(\.firstRunArrangement) private var arrangement

    var body: some View {
        FirstRunPadLayout(arrangement: arrangement, gap: arrangement.size(gap), footShare: footShare) {
            GeometryReader { proxy in
                picture(FirstRunCanvas(size: proxy.size))
                    .frame(width: proxy.size.width, height: proxy.size.height)
            }
            .clipped()
            .padding(FirstRunPadStage.edgeWidth)
            .anchorPreference(key: FirstRunHangingKey.self, value: .bounds) {
                [step: FirstRunHangingKey.Hung(hanging: hanging, place: $0)]
            }
            VStack(spacing: 0) { words }
            VStack(spacing: 0) { foot }
        }
    }
}

/// The room inside the frame, and how its drawing for a 13-inch iPad fits it.
struct FirstRunCanvas: Equatable {
    let size: CGSize

    private var scale: CGFloat { min(size.width / 754, size.height / 950) }

    func callAsFunction(_ drawn: CGFloat, atLeast least: CGFloat = 0) -> CGFloat {
        max(least, (drawn * scale).rounded(.down))
    }

    /// Side by side in a wide frame, one above the other in a tall one.
    var isWide: Bool { size.width > size.height }
}

private struct FirstRunPadLayout: Layout {
    let arrangement: FirstRunArrangement
    let gap: CGFloat
    let footShare: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: arrangement.box.size)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let width = arrangement.places(words: 0, foot: 0, gap: 0).words.width
        let heights = subviews.dropFirst().map { $0.sizeThatFits(.init(width: width, height: nil)).height }
        let places = arrangement.places(words: heights[0], foot: heights[1], gap: gap, footShare: footShare)
        for (view, place) in zip(subviews, [places.picture, places.words, places.foot]) {
            view.place(at: CGPoint(x: bounds.minX + place.minX, y: bounds.minY + place.minY),
                       proposal: ProposedViewSize(place.size))
        }
    }
}

/// The outline of the window, the stone and what hangs in it.
private struct FirstRunPadStage: View {
    static let edgeWidth: CGFloat = 3
    let arrangement: FirstRunArrangement
    let hanging: FirstRunHanging
    let picture: CGRect

    private var frame: CGRect { picture.insetBy(dx: -arrangement.stone, dy: -arrangement.stone) }
    private var isSide: Bool { arrangement.kind == .side }

    var body: some View {
        ZStack(alignment: .topLeading) {
            IronroadStyle.background.ignoresSafeArea()
            if !isSide, case .gate(let dim, let shade) = hanging.picture {
                // An upright iPad has the gate as every iPhone does, whole and behind the words.
                FirstRunGate(dim: dim, shade: shade, alignment: .top)
            } else {
                stone
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
                hung
                    .frame(width: picture.width, height: picture.height)
                    .offset(x: picture.minX, y: picture.minY)
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(PadPanes.outline, lineWidth: PadPanes.outlineWidth)
                    .frame(width: arrangement.box.width, height: arrangement.box.height)
                    .offset(x: arrangement.box.minX, y: arrangement.box.minY)
            }
        }
        .allowsHitTesting(false)
    }

    private var stone: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 14, bottomLeadingRadius: isSide ? 14 : 0,
                                           topTrailingRadius: isSide ? 0 : 14)
        return shape
            .fill(LinearGradient(stops: [.init(color: Color(hex: 0x4D4B40), location: 0),
                                         .init(color: Color(hex: 0x37362E), location: 0.45),
                                         .init(color: Color(hex: 0x2C2B24), location: 1)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay { Color.clear.stoneSurface(.clear, border: .clear, cornerRadius: 0, seed: 9_811).clipShape(shape) }
            .overlay { shape.strokeBorder(IronroadStyle.phoneBronze, lineWidth: 1) }
            .background { shape.stroke(FirstRunPalette.outline, lineWidth: 5) }
    }

    private var hung: some View {
        let shape = RoundedRectangle(cornerRadius: 4)
        return shape
            .fill(RadialGradient(stops: [.init(color: Color(hex: 0x3A3428), location: 0),
                                         .init(color: IronroadStyle.well, location: 0.62),
                                         .init(color: Color(hex: 0x1A1813), location: 1)],
                                 center: .init(x: 0.5, y: 0.46), startRadius: 0, endRadius: picture.height * 0.73))
            .overlay { Color.clear.stoneSurface(.clear, border: .clear, cornerRadius: 0, seed: 9_812) }
            .overlay { painting }
            .overlay {
                // The picture lies a little below the stone, so the stone shades its top.
                shape.stroke(.black.opacity(0.6), lineWidth: 20).blur(radius: 12).offset(y: 7)
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(hanging.edge, lineWidth: Self.edgeWidth) }
            .background { shape.stroke(FirstRunPalette.outline, lineWidth: 5) }
    }

    @ViewBuilder private var painting: some View {
        switch hanging.picture {
        case .plain: EmptyView()
        case .gate: FirstRunFilling(name: "WorldClosedGate", ratio: 995.0 / 1_580, above: 0.14)
        case .road: FirstRunFilling(name: "RoadwardenRoad", ratio: 1_024.0 / 1_536, above: 0.5)
        case .glow:
            RadialGradient(stops: [.init(color: Color(hex: 0x6A4A18), location: 0),
                                   .init(color: Color(hex: 0x4A3310), location: 0.3),
                                   .init(color: IronroadStyle.well.opacity(0), location: 0.78)],
                           center: .init(x: 0.5, y: 0.64), startRadius: 0,
                           endRadius: hypot(picture.width / 2, picture.height * 0.64))
        }
    }
}

/// A painting that fills its frame. `above` is the share of what does not fit
/// that is lost from the top; the rest goes from the bottom.
private struct FirstRunFilling: View {
    let name: String
    let ratio: CGFloat
    let above: CGFloat

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, proxy.size.height * ratio)
            let height = width / ratio
            Image(name).resizable().interpolation(.high)
                .frame(width: width, height: height)
                .offset(x: (proxy.size.width - width) / 2, y: (proxy.size.height - height) * above)
        }
        .clipped()
    }
}

// MARK: - Words and controls

/// Breaks words into lines of about one length, where the plain way fills the
/// first line and leaves the last one short.
struct FirstRunEvenLines: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(.init(width: proposal.width, height: nil)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let words = subviews.first else { return }
        func height(_ width: CGFloat) -> CGFloat { words.sizeThatFits(.init(width: width, height: nil)).height }
        let whole = height(bounds.width)
        var narrow = bounds.width / 4, wide = bounds.width
        while wide - narrow > 2 {
            let middle = (narrow + wide) / 2
            if height(middle) <= whole { wide = middle } else { narrow = middle }
        }
        words.place(at: CGPoint(x: bounds.midX, y: bounds.minY), anchor: .top, proposal: .init(width: wide, height: whole))
    }
}

struct FirstRunPadHeading: View {
    let text: String
    var size: CGFloat = 80
    @Environment(\.firstRunArrangement) private var arrangement

    init(_ text: String, size: CGFloat = 80) {
        self.text = text
        self.size = size
    }

    var body: some View {
        let size = arrangement.size(self.size, atLeast: 46)
        FirstRunEvenLines {
            Text(text)
                .font(IronroadStyle.gameFont(size: size))
                .lineSpacing(size * 0.08)
                .foregroundStyle(IronroadStyle.figure)
                .multilineTextAlignment(.center)
                .shadow(color: .black, radius: 0, x: 3, y: 3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
        }
    }
}

struct FirstRunPadLine: View {
    let text: String
    let size: CGFloat
    let colour: Color

    init(_ text: String, size: CGFloat, colour: Color = IronroadStyle.cream) {
        self.text = text
        self.size = size
        self.colour = colour
    }

    var body: some View {
        FirstRunEvenLines {
            Text(text)
                .font(IronroadStyle.gameFont(size: size))
                .lineSpacing(size * 0.25)
                .foregroundStyle(colour)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
        }
    }
}

/// The page marks, or the room for them, and the main button under it.
struct FirstRunPadFoot<Button: View>: View {
    var pips: Int?
    @ViewBuilder let button: Button
    @Environment(\.firstRunArrangement) private var arrangement

    var body: some View {
        ZStack(alignment: .top) {
            Color.clear
            if let pips { FirstRunPips(current: pips) }
        }
        .frame(height: arrangement.size(36, atLeast: 26))
        button
    }
}
