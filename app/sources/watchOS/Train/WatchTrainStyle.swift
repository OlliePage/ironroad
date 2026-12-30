import IronroadCore
import SwiftUI

/// The boards are drawn at 208 by 248 points, a 46 mm Watch. Every measure on a
/// page goes through this, so a 40 mm one shows the same page smaller.
struct WatchBoardScale: Equatable {
    let size: CGSize
    private var scale: CGFloat { min(size.width / 208, size.height / 248) }
    /// What a wider or narrower screen leaves at each side.
    private var side: CGFloat { (size.width - 208 * scale) / 2 }

    func callAsFunction(_ points: CGFloat) -> CGFloat { points * scale }
    func x(_ points: CGFloat) -> CGFloat { side + points * scale }
}

enum WatchTrainColour {
    static let heading = Color(hex: 0xFFD95A)
    static let cream = Color(hex: 0xF2E6C9)
    static let figure = Color(hex: 0xFFE93F)
    static let quiet = Color(hex: 0xA89E7E)
    static let done = Color(hex: 0x4CE887)
    static let toCome = Color(hex: 0x4A3D2A)
    static let amber = Color(hex: 0xE8A33D)
    static let gold = Color(hex: 0xC89A4A)
    static let line = Color(hex: 0x8B6A35)
    static let shade = Color(hex: 0x1A120C)
    static let well = Color(hex: 0x0C0906)
    static let launcher = Color(hex: 0x6B4A1C)
}

/// One whole screen, edge to edge, on the dark stone. The system's own clock
/// stands at its top right.
struct WatchTrainPage<Content: View>: View {
    var hasStone = true
    @ViewBuilder let content: (WatchBoardScale) -> Content

    var body: some View {
        GeometryReader { proxy in
            let scale = WatchBoardScale(size: proxy.size)
            ZStack(alignment: .topLeading) {
                if hasStone {
                    Image("WatchTrainStone").resizable().frame(width: proxy.size.width, height: proxy.size.height)
                }
                content(scale)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .clipped()
        }
        .ignoresSafeArea()
        .background(Color.black)
    }
}

/// One line of words, at the largest of `sizes` that fits. Shrinking it by a
/// scale factor would leave a drawn comma as tall as it was.
struct WatchTrainLine: View {
    let words: String
    let sizes: [CGFloat]
    let scale: WatchBoardScale

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(sizes, id: \.self) { size in
                IronroadStyle.wordsText(words, size: scale(size)).font(IronroadStyle.gameFont(size: scale(size))).lineLimit(1)
            }
        }
    }
}

extension View {
    /// At a board's own left, top, width and height.
    func placed(_ scale: WatchBoardScale, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat,
                alignment: Alignment = .center) -> some View {
        frame(width: scale(width), height: scale(height), alignment: alignment).offset(x: scale.x(x), y: scale(y))
    }

    /// Letters with a hard dark edge, as the boards have their large figures.
    func outlined(_ width: CGFloat) -> some View {
        let edge = WatchTrainColour.shade
        return shadow(color: edge, radius: 0, x: width).shadow(color: edge, radius: 0, x: -width)
            .shadow(color: edge, radius: 0, y: width).shadow(color: edge, radius: 0, y: -width)
    }
}

struct WatchTrainButtonStyle: ButtonStyle {
    enum Look { case gold, plain, red }
    let look: Look
    let scale: WatchBoardScale
    let width: CGFloat, height: CGFloat
    var corner: CGFloat = 13
    var text: CGFloat = 20
    /// Its size under the finger.
    var pressed: CGFloat = 0.96
    /// Flat, round-ended controls on the rowing pages, over a plain background.
    var onRiver = false

    private var colours: (top: UInt32, foot: UInt32, edge: UInt32, words: UInt32) {
        if onRiver {
            return switch look {
            case .gold: (0x916332, 0x6B4226, 0xFFE93F, 0xFFE93F)
            case .plain: (0x30291C, 0x272218, 0x715B33, 0xF2E6C9)
            case .red: (0x301810, 0x301810, 0x894534, 0xFF987C)
            }
        }
        return switch look {
        case .gold: (0x96612F, 0x65401F, 0xFFE93F, 0xFFE93F)
        case .plain: (0x2E2618, 0x1B160E, 0x6D5A38, 0xFFE7B0)
        case .red: (0x5E2119, 0x34110D, 0x9A3A2C, 0xFFA08C)
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: scale(corner), style: onRiver ? .circular : .continuous), colours = colours
        let edge: CGFloat = look == .gold ? 2 : 1
        configuration.label
            .font(IronroadStyle.gameFont(size: scale(text)))
            .foregroundStyle(Color(hex: colours.words))
            .frame(width: scale(width), height: scale(height))
            .background(shape.fill(LinearGradient(colors: [Color(hex: colours.top), Color(hex: colours.foot)], startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(onRiver && look == .red ? 0 : 0.7), radius: onRiver ? 0 : 3, y: onRiver ? scale(2) : 2))
            .overlay { shape.strokeBorder(Color(hex: colours.edge), lineWidth: onRiver ? scale(edge) : edge) }
            .brightness(configuration.isPressed ? 0.12 : 0)
            .scaleEffect(configuration.isPressed ? pressed : 1)
            .contentShape(shape)
    }
}

/// A picture in its dark frame.
struct WatchTrainFrame<Picture: View>: View {
    let scale: WatchBoardScale
    var side: CGFloat = 48
    var inside: CGFloat = 44
    @ViewBuilder let picture: Picture

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: scale(9))
        picture.frame(width: scale(inside), height: scale(inside))
            .frame(width: scale(side), height: scale(side))
            .background(shape.fill(WatchTrainColour.well))
            .overlay { shape.strokeBorder(WatchTrainColour.toCome) }
    }
}

/// An exercise's own picture, or the plain weight when it has none.
struct WatchExerciseArt: View {
    let templateID: String?

    var body: some View {
        if let name = ExercisePicture.assetName(templateID: templateID) {
            // As large as it is drawn. On whole pixels it would be three quarters of that here, and small in its frame.
            Image(name).resizable().interpolation(.none).scaledToFit()
        } else {
            WholePixelImage(assetName: "NavTrain", grid: 50, most: 1.1)
        }
    }
}

/// A brown card across the screen. The first one of a page has the brighter edge.
struct WatchTrainCard: ViewModifier {
    let scale: WatchBoardScale
    let isFirst: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: scale(14))
        content
            .padding(.horizontal, scale(9))
            .frame(width: scale(194), alignment: .leading)
            .frame(minHeight: scale(66))
            .background(shape.fill(LinearGradient(colors: isFirst ? [Color(hex: 0x3A2F1C), Color(hex: 0x221B10)] : [Color(hex: 0x2E2618), Color(hex: 0x1B160E)],
                                                 startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.7), radius: 2.5, y: 2))
            .overlay { shape.strokeBorder(isFirst ? WatchTrainColour.gold : Color(hex: 0x5F4D2E), lineWidth: isFirst ? 2 : 1) }
            .contentShape(shape)
    }
}

struct WatchCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.97 : 1).brightness(configuration.isPressed ? 0.08 : 0)
    }
}

/// One block for each set: green for done, yellow for the one shown, brown for those to come.
struct WatchSetBlocks: View {
    let block: LiveWorkout.Block
    let shown: UUID?
    let scale: WatchBoardScale
    let width: CGFloat, height: CGFloat
    /// What all of them may take, gaps included. Many sets have narrower blocks.
    let room: CGFloat

    var body: some View {
        let count = CGFloat(max(1, block.rows.count)), gap: CGFloat = count > 6 ? 2 : 4
        HStack(spacing: scale(gap)) {
            ForEach(block.rows) { row in
                RoundedRectangle(cornerRadius: scale(2))
                    .fill(row.id == shown ? WatchTrainColour.figure : row.loggedAt != nil ? WatchTrainColour.done : WatchTrainColour.toCome)
                    .frame(width: scale(min(width, max(2, (room - gap * (count - 1)) / count))), height: scale(height))
            }
        }
    }
}

struct WatchTrainTick: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.5))
            path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.36, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        }
    }
}

/// Two curved arrows, each after the other: the routines are being read again.
struct WatchTrainTurning: Shape {
    func path(in rect: CGRect) -> Path {
        let centre = CGPoint(x: rect.midX, y: rect.midY), radius = min(rect.width, rect.height) / 2
        func point(_ degrees: Double, _ reach: Double) -> CGPoint {
            CGPoint(x: centre.x + radius * reach * cos(degrees * .pi / 180), y: centre.y + radius * reach * sin(degrees * .pi / 180))
        }
        return Path { path in
            for start in [200.0, 20] {
                path.move(to: point(start, 1))
                path.addArc(center: centre, radius: radius, startAngle: .degrees(start), endAngle: .degrees(start + 130), clockwise: false)
                path.move(to: point(start + 100, 1.4))
                path.addLine(to: point(start + 134, 1))
                path.addLine(to: point(start + 92, 0.56))
            }
        }
    }
}

struct WatchTrainArrow: Shape {
    let isForward: Bool

    func path(in rect: CGRect) -> Path {
        let start = isForward ? rect.minX : rect.maxX, tip = isForward ? rect.maxX : rect.minX
        return Path { path in
            path.move(to: CGPoint(x: start, y: rect.minY))
            path.addLine(to: CGPoint(x: tip, y: rect.midY))
            path.addLine(to: CGPoint(x: start, y: rect.maxY))
        }
    }
}
