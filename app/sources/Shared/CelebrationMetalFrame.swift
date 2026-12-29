import SwiftUI

/// Native stone-and-bronze hardware, leaving the approved art and real text
/// as independent content. Decoration never receives a reward-screen tap.
struct CelebrationMetalFrame: View {
    var thickness: CGFloat = 8

    var body: some View {
        Canvas { context, size in
            let bounds = CGRect(origin: .zero, size: size).insetBy(dx: thickness / 2, dy: thickness / 2)
            let bronze = Color(red: 0.48, green: 0.35, blue: 0.18)
            let highlight = Color(red: 0.78, green: 0.61, blue: 0.32)
            context.stroke(Path(bounds), with: .color(.black.opacity(0.9)), lineWidth: thickness + 2)
            context.stroke(Path(bounds), with: .linearGradient(
                Gradient(colors: [highlight, bronze, Color(red: 0.24, green: 0.20, blue: 0.14)]),
                startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)), lineWidth: thickness)
            context.stroke(Path(bounds.insetBy(dx: thickness / 2, dy: thickness / 2)),
                           with: .color(highlight.opacity(0.6)), lineWidth: 1)
            let side = thickness * 2.5
            for x in [CGFloat(0), size.width - side] {
                for y in [CGFloat(0), size.height - side] {
                    let plate = CGRect(x: x + 1, y: y + 1, width: side - 2, height: side - 2)
                    let path = Path(roundedRect: plate, cornerRadius: thickness / 3)
                    context.fill(path, with: .linearGradient(Gradient(colors: [highlight, bronze, .black]),
                        startPoint: plate.origin, endPoint: CGPoint(x: plate.maxX, y: plate.maxY)))
                    context.stroke(path, with: .color(.black.opacity(0.85)), lineWidth: 1)
                    let rivet = CGRect(x: x + side * 0.36, y: y + side * 0.36, width: side * 0.28, height: side * 0.28)
                    context.fill(Path(ellipseIn: rivet), with: .color(highlight))
                    context.stroke(Path(ellipseIn: rivet), with: .color(.black.opacity(0.8)), lineWidth: 1)
                }
            }
        }
        .allowsHitTesting(false)
    }
}
