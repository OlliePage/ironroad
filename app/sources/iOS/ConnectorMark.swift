import SwiftUI

/// Everything outside the game that Ironroad is joined to.
enum Connector: CaseIterable {
    case apple, health, hevy, watch
}

/// A connector's mark: Apple's logo, Apple Health's heart and Hevy's name on
/// white as the Log has them, and a Watch with a pulse on it.
struct ConnectorMark: View {
    let connector: Connector
    let size: CGFloat

    var body: some View {
        switch connector {
        case .apple:
            Image(systemName: "apple.logo").resizable().scaledToFit()
                .foregroundStyle(.black)
                .frame(height: size * 0.62).offset(y: -size * 0.02)
                .frame(width: size, height: size)
                .background(.white, in: shape)
        case .health: LogBadgeMark(badge: .health, size: size)
        case .hevy: LogBadgeMark(badge: .hevy, size: size)
        case .watch:
            Canvas { context, area in Self.draw(in: &context, size: area) }
                .frame(width: size * 0.5, height: size * 0.68)
                .frame(width: size, height: size)
                .background(Color(hex: 0x23201A), in: shape)
                .overlay { shape.strokeBorder(Color(hex: 0x6D5A38), lineWidth: 1) }
        }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: LogBadgeMark.radius(size)) }

    /// On a grid of 24 by 34.
    private static func draw(in context: inout GraphicsContext, size: CGSize) {
        context.scaleBy(x: size.width / 24, y: size.height / 34)
        func line(_ points: [(CGFloat, CGFloat)], closed: Bool = false) -> Path {
            Path { path in
                path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
                if closed { path.closeSubpath() }
            }
        }
        for strap in [[(7, 1), (17, 1), (18, 7), (6, 7)], [(7, 33), (17, 33), (18, 27), (6, 27)]] as [[(CGFloat, CGFloat)]] {
            context.fill(line(strap, closed: true), with: .color(Color(hex: 0x8F8468)))
        }
        let face = Path(roundedRect: CGRect(x: 3, y: 6, width: 18, height: 22), cornerRadius: 5)
        context.fill(face, with: .color(Color(hex: 0x0B0B0B)))
        context.stroke(face, with: .color(IronroadStyle.cream), lineWidth: 2)
        context.stroke(line([(22, 14), (22, 19)]), with: .color(IronroadStyle.cream), lineWidth: 2)
        context.stroke(line([(6.5, 18), (9.5, 18), (11, 14), (13.5, 21), (15, 18), (17.5, 18)]),
                       with: .color(Color(hex: 0xFF6B5B)), lineWidth: 1.8)
    }
}
