import SwiftUI

enum FitnessXPStyle {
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

    static func gameFont(size: CGFloat) -> Font {
        // VT323 is used by the web mock-up. System monospace is the bundled,
        // offline-safe fallback until the typeface is added as an app asset.
        .system(size: size, weight: .regular, design: .monospaced)
    }
}

extension Color {
    fileprivate init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

extension View {
    func stoneSurface(
        _ colour: Color,
        border: Color = FitnessXPStyle.tileEdge,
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
