import CoreText
import IronroadCore
import SwiftUI

enum IronroadStyle {
    static let background = Color(hex: 0x141109)
    static let frame = Color(hex: 0x3B3A31)
    static let well = Color(hex: 0x23201A)
    static let tile = Color(hex: 0x55524A)
    static let selectedTile = Color(hex: 0x6B4A33)
    static let laggingTile = Color(hex: 0x6E5426)
    static let decayingTile = Color(hex: 0x5C3128)
    static let inset = Color(hex: 0x0A0906)
    static let edge = Color(hex: 0x14120C)
    static let tileEdge = Color(hex: 0x1C1913)

    static let figure = Color(hex: 0xFFE93F)
    static let cream = Color(hex: 0xF2E6C9)
    static let muted = Color(hex: 0xA89E7E)
    static let subdued = Color(hex: 0x6D654E)
    static let header = Color(hex: 0x8F8468)
    static let progress = Color(hex: 0x4CE887)
    static let lagging = Color(hex: 0xE8A33D)
    static let levelUp = Color(hex: 0xF2C94C)
    static let decay = Color(hex: 0xD8433B)
    static let decayText = Color(hex: 0xFF6B5B)
    static let darkLabel = Color(hex: 0x241F16)

    // The fight's three card tints and its two resource colours. Guard and
    // skill are the only cool colours in the app; they mark cards that are
    // not attacks.
    static let fightGuard = Color(hex: 0x6FA8DC)
    static let fightSkill = Color(hex: 0x5FC8B8)
    static let fightStamina = Color(hex: 0x7FB3E6)
    static let fightChi = levelUp

    // The skill lattice follows the supplied OSRS-inspired reference: a cool
    // slate face set inside a narrow, warm stone bevel.  Keeping these colours
    // separate from the rest of the app lets the navigation chrome stay warm
    // while the skill cells read as one interlocking panel.
    static let skillCanvas = Color(hex: 0x2C2C2C)
    static let skillStone = Color(hex: 0x4E4E4C)
    static let skillStoneDecaying = Color(hex: 0x5C3C38)
    static let skillBevel = Color(hex: 0x7E6951)
    static let skillBevelShade = Color(hex: 0x514536)
    static let skillEdge = Color(hex: 0x312F2D)
    static let skillInnerEdge = Color(hex: 0x444441)

    // A warmer, denser palette for the phone's RuneLite-style stat panel.
    // These are separate from the base colours so the compact phone treatment
    // does not silently restyle the watch navigation surfaces.
    static let phoneFrame = Color(hex: 0x4B3C27)
    static let phoneRail = Color(hex: 0x33291C)
    static let phoneWell = skillCanvas
    static let phoneTile = skillStone
    static let phoneSelectedTile = Color(hex: 0x77502B)
    static let phoneBronze = Color(hex: 0x8B6A35)
    static let phoneBevelLight = skillBevel
    static let phoneBevelDark = Color(hex: 0x171109)
    static let phoneProgress = progress
    static let phoneTileBorder = skillEdge
    static let phoneTileInset = skillBevel
    static let phoneJunction = skillCanvas

    // The Achievements list's OSRS-style diary progress bar (it-diaries-polish):
    // a segment's own empty fill and border, kept apart from the rest of the
    // phone palette since nothing else needs a tile this dark. `progress`
    // (green) and `lagging` (orange) already serve the done/partial fills.
    static let diaryBarEmpty = Color(hex: 0x2A2620)
    static let diaryBarEmptyBorder = Color(hex: 0x171109)
    static let diaryBarGap = Color(hex: 0x0A0906)

    static func gameFont(size: CGFloat) -> Font {
        if let runeScapeFontName {
            return .custom(runeScapeFontName, size: size, relativeTo: .body)
        }

        // Keep previews and development builds usable if the bundled resource
        // is ever removed or damaged.
        return .system(size: size, weight: .regular, design: .monospaced)
    }

    /// The diary celebration's type (nt-diary-celebration): Pixelify Sans,
    /// the face the approved prototype is drawn in, bundled under
    /// `Apps/Shared/Fonts` (SIL Open Font License, `PixelifySans-OFL.txt`).
    /// Scales with Dynamic Type like `gameFont`; falls back to it if the
    /// resource is missing.
    static func celebrationFont(size: CGFloat) -> Font {
        if let pixelifyFontName {
            return .custom(pixelifyFontName, size: size, relativeTo: .body)
        }
        return gameFont(size: size)
    }

    static let pixelifyFontName: String? = registerBundledFont("PixelifySans")

    /// Registers the bundled bitmap typeface in each app process. Runtime
    /// registration keeps the shared iOS/watchOS setup in one place instead
    /// of maintaining separate generated Info.plist font arrays.
    private static let runeScapeFontName: String? = registerBundledFont("runescape_uf")

    private static func registerBundledFont(_ resource: String) -> String? {
        guard let url = Bundle.main.url(
            forResource: resource,
            withExtension: "ttf"
        ),
        let descriptors = CTFontManagerCreateFontDescriptorsFromURL(
            url as CFURL
        ) as? [CTFontDescriptor],
        let descriptor = descriptors.first,
        let postScriptName = CTFontDescriptorCopyAttribute(
            descriptor,
            kCTFontNameAttribute
        ) as? String
        else {
            return nil
        }

        let registered = CTFontManagerRegisterFontsForURL(
            url as CFURL,
            .process,
            nil
        )
        if registered {
            return postScriptName
        }

        // Registration returns false when Preview has already registered the
        // same face. Only use it when CoreText can still resolve the requested
        // PostScript name; every other failure falls through to monospace.
        let resolved = CTFontCreateWithName(postScriptName as CFString, 12, nil)
        return CTFontCopyPostScriptName(resolved) as String == postScriptName
            ? postScriptName
            : nil
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

extension View {
    /// Names a container for UI tests as an empty element behind its content.
    /// `.accessibilityIdentifier` on the container itself replaces the
    /// identifier of every element inside it.
    func containerIdentifier(_ identifier: String) -> some View {
        background { Color.clear.allowsHitTesting(false).accessibilityIdentifier(identifier) }
    }

    func stoneSurface(
        _ colour: Color,
        border: Color = IronroadStyle.tileEdge,
        cornerRadius: CGFloat,
        seed: UInt64,
        shadow: Bool = false
    ) -> some View {
        modifier(
            StoneSurfaceModifier(
                colour: colour,
                border: border,
                cornerRadius: cornerRadius,
                seed: seed,
                shadow: shadow
            )
        )
    }

    /// The shared skill-cell treatment used by the phone and Watch grids.
    /// Adjacent chamfers expose the dark gutter and form the small concave
    /// junctions visible in the supplied reference.
    func skillTileSurface(
        colour: Color = IronroadStyle.skillStone,
        seed: UInt64,
        cornerCut: CGFloat
    ) -> some View {
        modifier(
            SkillTileSurfaceModifier(
                colour: colour,
                seed: seed,
                cornerCut: cornerCut
            )
        )
    }
}

struct SkillTileShape: InsettableShape {
    let cornerCut: CGFloat
    var insetAmount: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let bounds = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard bounds.width > 0, bounds.height > 0 else { return Path() }

        let cut = min(
            max(0, cornerCut - insetAmount * 0.35),
            min(bounds.width, bounds.height) / 2
        )

        return Path { path in
            let step = cut / 3

            path.move(to: CGPoint(x: bounds.minX + cut, y: bounds.minY))
            path.addLine(to: CGPoint(x: bounds.maxX - cut, y: bounds.minY))
            path.addLine(to: CGPoint(x: bounds.maxX - cut + step, y: bounds.minY + step))
            path.addLine(to: CGPoint(x: bounds.maxX - cut + step * 2, y: bounds.minY + step * 2))
            path.addLine(to: CGPoint(x: bounds.maxX, y: bounds.minY + cut))
            path.addLine(to: CGPoint(x: bounds.maxX, y: bounds.maxY - cut))
            path.addLine(to: CGPoint(x: bounds.maxX - step, y: bounds.maxY - cut + step))
            path.addLine(to: CGPoint(x: bounds.maxX - step * 2, y: bounds.maxY - cut + step * 2))
            path.addLine(to: CGPoint(x: bounds.maxX - cut, y: bounds.maxY))
            path.addLine(to: CGPoint(x: bounds.minX + cut, y: bounds.maxY))
            path.addLine(to: CGPoint(x: bounds.minX + step * 2, y: bounds.maxY - step))
            path.addLine(to: CGPoint(x: bounds.minX + step, y: bounds.maxY - step * 2))
            path.addLine(to: CGPoint(x: bounds.minX, y: bounds.maxY - cut))
            path.addLine(to: CGPoint(x: bounds.minX, y: bounds.minY + cut))
            path.addLine(to: CGPoint(x: bounds.minX + step, y: bounds.minY + step * 2))
            path.addLine(to: CGPoint(x: bounds.minX + step * 2, y: bounds.minY + step))
            path.closeSubpath()
        }
    }

    func inset(by amount: CGFloat) -> SkillTileShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }
}

private struct SkillTileSurfaceModifier: ViewModifier {
    let colour: Color
    let seed: UInt64
    let cornerCut: CGFloat

    func body(content: Content) -> some View {
        let shape = SkillTileShape(cornerCut: cornerCut)
        let bevelShape = shape.inset(by: 0.8)
        let faceShape = shape.inset(by: 2.5)

        content
            .background {
                ZStack {
                    shape
                        .fill(IronroadStyle.skillEdge)
                    bevelShape
                        .fill(IronroadStyle.skillBevelShade)
                    bevelShape
                        .stroke(IronroadStyle.skillBevel, lineWidth: 1.35)
                    faceShape
                        .fill(colour)
                        .overlay {
                            LinearGradient(
                                colors: [
                                    .white.opacity(0.035),
                                    .clear,
                                    .black.opacity(0.06)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            .clipShape(faceShape)
                        }
                        .overlay {
                            SkillTileGrain(seed: seed)
                                .clipShape(faceShape)
                        }
                }
            }
            .overlay {
                shape
                    .stroke(.black.opacity(0.72), lineWidth: 0.8)
            }
            .overlay {
                faceShape
                    .stroke(IronroadStyle.skillInnerEdge, lineWidth: 0.8)
            }
            .clipShape(shape)
    }
}

private struct SkillTileGrain: View {
    let seed: UInt64

    var body: some View {
        Canvas(opaque: false, rendersAsynchronously: true) { context, size in
            var random = StoneRandom(seed: seed &+ 0x517C_C1B7)
            let count = max(20, Int((size.width * size.height) / 360))

            for index in 0..<count {
                let side = 1.5 + random.unit * 4.5
                let point = CGPoint(
                    x: random.unit * size.width,
                    y: random.unit * size.height
                )
                let colour = index.isMultiple(of: 3)
                    ? Color.white.opacity(0.018)
                    : Color.black.opacity(0.024)
                context.fill(
                    Path(
                        CGRect(
                            x: point.x,
                            y: point.y,
                            width: side,
                            height: side
                        )
                    ),
                    with: .color(colour)
                )
            }
        }
        .allowsHitTesting(false)
    }
}

private struct StoneSurfaceModifier: ViewModifier {
    let colour: Color
    let border: Color
    let cornerRadius: CGFloat
    let seed: UInt64
    let shadow: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)

        content
            .background {
                shape
                    .fill(colour)
                    .overlay {
                        StoneNoise(seed: seed)
                            .clipShape(shape)
                    }
            }
            .overlay {
                shape.stroke(border, lineWidth: 1)
            }
            .overlay {
                shape.stroke(
                    LinearGradient(
                        colors: [
                            .white.opacity(0.15),
                            .clear,
                            .black.opacity(0.52)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
                .padding(1)
            }
            .shadow(
                color: shadow ? .black.opacity(0.55) : .clear,
                radius: shadow ? 17 : 0,
                y: shadow ? 10 : 0
            )
    }
}

private struct StoneNoise: View {
    let seed: UInt64

    var body: some View {
        Canvas(opaque: false, rendersAsynchronously: true) { context, size in
            var random = StoneRandom(seed: seed)
            let count = max(24, Int((size.width * size.height) / 180))

            for index in 0..<count {
                let x = random.unit * size.width
                let y = random.unit * size.height
                let side = 0.6 + random.unit * 1.8
                let colour = index.isMultiple(of: 3)
                    ? Color.white.opacity(0.035)
                    : Color.black.opacity(0.055)
                context.fill(
                    Path(CGRect(x: x, y: y, width: side, height: side)),
                    with: .color(colour)
                )
            }
        }
        .allowsHitTesting(false)
    }
}

private struct StoneRandom {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
    }

    var unit: Double {
        mutating get {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double(state >> 11) / Double(1 << 53)
        }
    }
}

/// XP as the player reads it: "+1,234 XP", whole and grouped, in the game font
/// at one of three sizes so XP never appears in a fourth type style.
struct XPAmount: View {
    enum Size {
        case small, medium, large

        var points: CGFloat {
            switch self {
            case .small: 13
            case .medium: 17
            case .large: 25
            }
        }

        var font: Font { IronroadStyle.gameFont(size: points) }
    }

    enum Sign {
        /// "+16,435": XP gained, the usual case.
        case gain
        /// "−120" (a true minus): XP lost, such as a night of atrophy.
        case loss
        /// "16,435": a running total.
        case none
    }

    /// The amount; a loss may pass its magnitude with `sign: .loss`.
    let value: Double
    var size: Size = .medium
    var sign: Sign = .gain
    /// Off where a separate "XP" caption already sits under the figure.
    var showsUnit = true
    var colour: Color = IronroadStyle.progress

    var text: String {
        let figure = XPFormat.whole(value)
        // `XPFormat.whole` writes the magnitude, so a negative amount must
        // not be left to read as a gain: it takes the minus whatever the
        // caller asked for, unless it rounds to a plain zero.
        let prefix = switch sign {
        case .gain: value < 0 && figure != "0" ? "−" : "+"
        case .loss: "−"
        case .none: value < 0 && figure != "0" ? "−" : ""
        }
        return prefix + figure + (showsUnit ? " XP" : "")
    }

    var body: some View {
        Text(text)
            .font(size.font)
            .foregroundStyle(colour)
            .lineLimit(1)
            .fixedSize()
    }
}

/// A tile's name above its value. Neither text scales down: the name keeps its
/// one line at a width the layout reserves (`TileLabelMetrics`), and the value
/// sits below it instead of competing with it for width.
struct TileLabel<Value: View>: View {
    static var nameSize: CGFloat { 9 }
    static var nameTracking: CGFloat { 0.3 }

    let name: String
    @ViewBuilder var value: () -> Value

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name)
                .font(.system(size: Self.nameSize, weight: .heavy))
                .tracking(Self.nameTracking)
                .foregroundStyle(IronroadStyle.cream)
                .lineLimit(1)
                .layoutPriority(1)
            value()
        }
    }
}
