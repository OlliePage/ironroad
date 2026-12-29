import IronroadCore
import SwiftUI

/// Colours for the lamp ritual, copied from the approved render's helpers
/// (`design/concepts/items/2026-10-03-lamp-ritual/source/render.cjs`: `panel`,
/// `bar`, `button`). The render, not IronroadStyle, is the authority for this
/// screen, so the values live here rather than in the shared palette.
enum PhoneLampRitualPalette {
    static let panelTop = Color(lampHex: 0x303228, opacity: 0.96)
    static let panelBottom = Color(lampHex: 0x161B16, opacity: 0.96)
    static let panelBorder = Color(lampHex: 0x777054)
    static let panelSelectedBorder = Color(lampHex: 0xE0BE61)
    static let panelHairline = Color(lampHex: 0xBFA77C, opacity: 0.14)
    static let panelShadow = Color.black.opacity(0.67)

    static let barTrack = Color(lampHex: 0x0B0D09)
    static let barTrackBorder = Color(lampHex: 0x6C6343, opacity: 0.27)
    static let barGreenTop = Color(lampHex: 0x9EAE54)
    static let barGreenBottom = Color(lampHex: 0x50632C)
    static let barGoldStart = Color(lampHex: 0xC89029)
    static let barGoldEnd = Color(lampHex: 0xFFF3A5)
    static let barGoldGlow = Color(lampHex: 0xFFE383)

    static let primaryTop = Color(lampHex: 0xF5CA67)
    static let primaryBottom = Color(lampHex: 0xB77724)
    static let primaryBorder = Color(lampHex: 0xFFE398)
    static let primaryText = Color(lampHex: 0x271A0C)
    static let secondaryTop = Color(lampHex: 0x373229)
    static let secondaryBottom = Color(lampHex: 0x221E17)
    static let secondaryBorder = Color(lampHex: 0x716044)
    static let buttonShadow = Color.black.opacity(0.53)

    static let holdFillStart = Color(lampHex: 0xC98D29)
    static let holdFillEnd = Color(lampHex: 0xFFE887)
    static let holdLeadingEdge = Color(lampHex: 0xFFF2A0)

    static let screen = Color(lampHex: 0x141109)
    static let lowerShade = Color(lampHex: 0x141109, opacity: 0.53)
    static let doneFill = Color(lampHex: 0x353126, opacity: 0.87)
    static let doneBorder = Color(lampHex: 0x766549)
    static let chipSelectedFill = Color(lampHex: 0xB9842C)
    static let chipSelectedBorder = Color(lampHex: 0xFFE5A0)
    static let chipSelectedText = Color(lampHex: 0xFFF0B9)
    static let chipFill = Color(lampHex: 0x191A15)
    static let chipBorder = Color(lampHex: 0x65583E)
    static let levelUpFill = Color(lampHex: 0xD4AD48)
    static let levelUpBorder = Color(lampHex: 0xFFEDA1)
    static let levelUpText = Color(lampHex: 0x241B0B)
    static let grabHandle = Color(lampHex: 0xA89E7E, opacity: 0.4)
    static let heroGlow = Color(lampHex: 0xDCA946)
    static let heroFlameGlow = Color(lampHex: 0xFFF0A0)
    static let revealGlow = Color(lampHex: 0xEFB858)
    static let revealCoreGlow = Color(lampHex: 0xFFF0BC)
    static let revealHalo = Color(lampHex: 0xFFF6D6)
    static let revealMote = Color(lampHex: 0xFFF6D6)
    static let resultGlow = Color(lampHex: 0xD99E3D)
    static let resultCoreGlow = Color(lampHex: 0xFFDF7C)
    static let resultXP = Color(lampHex: 0xFFF5D9)
    static let resultShade = Color.black.opacity(0.22)
    static let messageFill = Color(lampHex: 0x151811, opacity: 0.8)
}

private extension Color {
    init(lampHex hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

// MARK: - Panel

/// The render's framed panel: dark olive gradient, bronze rim (gold and
/// thicker when selected), a faint inner hairline and a soft drop shadow.
/// Canvas shadow blur 8 corresponds to a SwiftUI radius of about 4.
struct PhoneLampRitualPanelBackground: View {
    var selected = false
    var cornerRadius: CGFloat = 7

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        shape
            .fill(LinearGradient(colors: [PhoneLampRitualPalette.panelTop, PhoneLampRitualPalette.panelBottom],
                                 startPoint: .top, endPoint: .bottom))
            .overlay(shape.stroke(selected ? PhoneLampRitualPalette.panelSelectedBorder : PhoneLampRitualPalette.panelBorder,
                                  lineWidth: selected ? 1.6 : 1))
            .shadow(color: PhoneLampRitualPalette.panelShadow, radius: 4, y: 3)
            .overlay(
                RoundedRectangle(cornerRadius: max(cornerRadius - 1, 0), style: .continuous)
                    .inset(by: 1.5)
                    .stroke(PhoneLampRitualPalette.panelHairline, lineWidth: 0.7)
            )
            .overlay(PhoneLampRitualSpeckle().clipShape(shape.inset(by: 2)))
            .allowsHitTesting(false)
    }
}

/// The render's deterministic grain: one 1.3 pt square per 170 pt², alternating
/// a near-invisible light fleck and a faint dark one. Same placement formula
/// as `render.cjs`, so it is stable between frames and costs one Canvas pass.
private struct PhoneLampRitualSpeckle: View {
    var body: some View {
        Canvas { context, size in
            let w = Int(size.width), h = Int(size.height)
            guard w > 0, h > 0 else { return }
            let light = Color(lampHex: 0xFFF7D1, opacity: 0.027)
            let dark = Color.black.opacity(0.14)
            for i in 0..<(w * h / 170) {
                let rect = CGRect(x: CGFloat((i * 73 + 17) % w), y: CGFloat((i * 47 + 13) % h), width: 1.3, height: 1.3)
                context.fill(Path(rect), with: .color(i.isMultiple(of: 2) ? dark : light))
            }
        }
    }
}

struct PhoneLampRitualPanel: ViewModifier {
    var selected = false
    var cornerRadius: CGFloat = 7

    func body(content: Content) -> some View {
        content.background(PhoneLampRitualPanelBackground(selected: selected, cornerRadius: cornerRadius))
    }
}

extension View {
    func lampRitualPanel(selected: Bool = false, cornerRadius: CGFloat = 7) -> some View {
        modifier(PhoneLampRitualPanel(selected: selected, cornerRadius: cornerRadius))
    }
}

// MARK: - Progress bar

/// Green existing progress, then the gold contribution. The gold gradient
/// spans the whole bar, as in the render, so a short slice near the end is
/// at its brightest. The glowing end marker is at least 3 pt wide so a 2%
/// gain stays visible; the slice itself is never widened.
struct PhoneLampRitualBarStyle: View {
    let current: Double
    let gain: Double
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let filled = width * min(max(current, 0), 1)
            let slice = width * min(max(gain, 0), max(1 - current, 0))
            ZStack(alignment: .leading) {
                Capsule().fill(PhoneLampRitualPalette.barTrack)
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(LinearGradient(colors: [PhoneLampRitualPalette.barGreenTop, PhoneLampRitualPalette.barGreenBottom],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(width: filled)
                    if gain > 0, slice > 0 {
                        // Gradient end points are in the slice's own unit space, stretched so
                        // the colours line up with a gradient across the whole bar.
                        Rectangle()
                            .fill(LinearGradient(colors: [PhoneLampRitualPalette.barGoldStart, PhoneLampRitualPalette.barGoldEnd],
                                                 startPoint: UnitPoint(x: -filled / slice, y: 0.5),
                                                 endPoint: UnitPoint(x: (width - filled) / slice, y: 0.5)))
                            .frame(width: slice)
                            .shadow(color: PhoneLampRitualPalette.barGoldGlow, radius: 3.5)
                            .offset(x: filled)
                        Capsule().fill(PhoneLampRitualPalette.barGoldEnd)
                            .frame(width: 3, height: height + 4)
                            .shadow(color: PhoneLampRitualPalette.barGoldGlow, radius: 4)
                            .offset(x: max(0, min(width - 3, filled + slice - 1.5)))
                    }
                }
                .frame(width: width, height: height, alignment: .leading)
                .clipShape(Capsule().inset(by: 1))
            }
            .overlay(Capsule().stroke(PhoneLampRitualPalette.barTrackBorder, lineWidth: 0.7))
        }
        .frame(height: height)
    }
}

// MARK: - Buttons

struct PhoneLampRitualPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(IronroadStyle.gameFont(size: 21)).frame(maxWidth: .infinity, minHeight: 52)
            .background(PhoneLampRitualCapsule(top: PhoneLampRitualPalette.primaryTop,
                                               bottom: PhoneLampRitualPalette.primaryBottom,
                                               border: PhoneLampRitualPalette.primaryBorder))
            .foregroundStyle(PhoneLampRitualPalette.primaryText)
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

struct PhoneLampRitualSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(IronroadStyle.gameFont(size: 21)).frame(maxWidth: .infinity, minHeight: 48)
            .background(PhoneLampRitualCapsule(top: PhoneLampRitualPalette.secondaryTop,
                                               bottom: PhoneLampRitualPalette.secondaryBottom,
                                               border: PhoneLampRitualPalette.secondaryBorder))
            .foregroundStyle(IronroadStyle.cream)
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// The render's button body: vertical gradient capsule, 1 pt rim, soft shadow.
struct PhoneLampRitualCapsule: View {
    let top: Color
    let bottom: Color
    let border: Color

    var body: some View {
        Capsule()
            .fill(LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom))
            .overlay(Capsule().strokeBorder(border, lineWidth: 1))
            .shadow(color: PhoneLampRitualPalette.buttonShadow, radius: 4, y: 3)
    }
}

/// Track and fill for the hold-to-rub control: the secondary capsule, a gold
/// fill whose gradient spans the full width, and a 1.5 pt bright leading
/// edge. The two-colour label stays with `PhoneLampHoldButton`, which lays
/// it over this.
struct PhoneLampRitualHoldTrack: View {
    let progress: Double

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let filled = width * min(max(progress, 0), 1)
            ZStack(alignment: .leading) {
                PhoneLampRitualCapsule(top: PhoneLampRitualPalette.secondaryTop,
                                       bottom: PhoneLampRitualPalette.secondaryBottom,
                                       border: PhoneLampRitualPalette.secondaryBorder)
                if filled > 0 {
                    ZStack(alignment: .leading) {
                        Rectangle()
                            .fill(LinearGradient(colors: [PhoneLampRitualPalette.holdFillStart, PhoneLampRitualPalette.holdFillEnd],
                                                 startPoint: .leading, endPoint: UnitPoint(x: width / filled, y: 0.5)))
                            .frame(width: filled)
                        Rectangle().fill(PhoneLampRitualPalette.holdLeadingEdge)
                            .frame(width: 1.5)
                            .offset(x: max(0, filled - 1))
                    }
                    // Clip to the whole track, so only the left end is rounded and the fill
                    // ends in the render's flat bright edge.
                    .frame(width: width, alignment: .leading)
                    .clipShape(Capsule())
                }
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Screen furniture

/// The stone plate with its baked bronze rail. The render draws it from just
/// under the status bar to 20 pt above the bottom edge, squashed about 9%
/// vertically, so the rail clears the Dynamic Island and the home indicator;
/// an uncropped aspect fill over the whole screen would run the top rail
/// through the island. The lower 61% inside the rail is darkened as in the
/// render's `start`, so the tiles read against it.
struct PhoneLampRitualStoneBackdrop: View {
    let safeTop: CGFloat

    static func plate(screenHeight: CGFloat, safeTop: CGFloat) -> (top: CGFloat, height: CGFloat) {
        let top = max(safeTop - 10, 0)
        return (top, max(screenHeight - top - 20, 0))
    }

    /// Screen y of the inner edge of the plate's baked bottom rail, measured on the master
    /// (row 1757 of 1849), so content that scrolls can stop short of it.
    static func bottomRailTop(screenHeight: CGFloat, safeTop: CGFloat) -> CGFloat {
        let plate = plate(screenHeight: screenHeight, safeTop: safeTop)
        return plate.top + plate.height * 0.95
    }

    var body: some View {
        GeometryReader { proxy in
            let (top, height) = Self.plate(screenHeight: proxy.size.height, safeTop: safeTop)
            ZStack(alignment: .topLeading) {
                PhoneLampRitualPalette.screen
                Image("LampRitualStone").resizable()
                    .frame(width: proxy.size.width, height: height)
                    .offset(y: top)
                PhoneLampRitualPalette.lowerShade
                    .frame(width: proxy.size.width * 0.915, height: height * 0.597)
                    .offset(x: proxy.size.width * 0.042, y: top + height * 0.39)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// The render's `glow`: a radial falloff that holds 53% of the colour at 40%
/// of the radius, drawn at `strength` opacity.
struct PhoneLampRitualGlow: View {
    let color: Color
    let radius: CGFloat
    let strength: Double

    var body: some View {
        Circle()
            .fill(RadialGradient(stops: [.init(color: color, location: 0),
                                         .init(color: color.opacity(0.53), location: 0.4),
                                         .init(color: color.opacity(0), location: 1)],
                                 center: .center, startRadius: 0, endRadius: radius))
            .frame(width: radius * 2, height: radius * 2)
            .opacity(strength)
            .allowsHitTesting(false)
    }
}

/// The gold "LEVEL UP" plate that sits across a tile's top edge.
struct PhoneLampRitualLevelUpPlate: View {
    var regained: Int?

    var body: some View {
        Text(regained.map { LampRitualCopy.backTo($0).uppercased() } ?? LampRitualCopy.levelUpBadge).font(IronroadStyle.gameFont(size: 11))
            .foregroundStyle(PhoneLampRitualPalette.levelUpText)
            .lineLimit(1).fixedSize().padding(.horizontal, regained == nil ? 0 : 5)
            .frame(minWidth: 61).frame(height: 14)
            .background(RoundedRectangle(cornerRadius: 3).fill(PhoneLampRitualPalette.levelUpFill))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(PhoneLampRitualPalette.levelUpBorder, lineWidth: 0.6))
    }
}

/// The four-point star after a level caption the lamp reaches, drawn as in
/// the render rather than as a text glyph so it matches the pixel font.
struct PhoneLampRitualStar: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let outer = min(rect.width, rect.height) / 2
        let inner = outer * 2 / 7
        var path = Path()
        path.move(to: CGPoint(x: c.x, y: c.y - outer))
        path.addLine(to: CGPoint(x: c.x + inner, y: c.y - inner))
        path.addLine(to: CGPoint(x: c.x + outer, y: c.y))
        path.addLine(to: CGPoint(x: c.x + inner, y: c.y + inner))
        path.addLine(to: CGPoint(x: c.x, y: c.y + outer))
        path.addLine(to: CGPoint(x: c.x - inner, y: c.y + inner))
        path.addLine(to: CGPoint(x: c.x - outer, y: c.y))
        path.addLine(to: CGPoint(x: c.x - inner, y: c.y - inner))
        path.closeSubpath()
        return path
    }
}

extension View {
    /// Names a whole screen for UI tests without wrapping its children: an identifier on a
    /// plain container is pushed down onto every child and replaces their own, so it goes on
    /// an empty backdrop instead.
    func identifiedBackdrop(_ identifier: String) -> some View {
        background { Color.clear.accessibilityIdentifier(identifier) }
    }
}
