import IronroadCore
import SwiftUI

/// The weights are one small painting, shared across orientations and loads.
/// Draw in road coordinates so each rim and its shadow stay together.
struct RestIron: View {
    let wide: Bool
    let plates: [Double]
    let bells: Int
    let light: Double

    struct Disc {
        let x, width, height: CGFloat
        let colour: Color
    }

    /// One sleeve, inside to outside. The plate rule has already chosen the load.
    static func sleeve(_ plates: [Double]) -> [Disc] {
        let shapes: [(height: CGFloat, rim: CGFloat, colour: Color)] = plates.map { kg in
            switch kg {
            case 20: (26.8, 5.45, Color(hex: 0x547AAE))
            case 10: (20.3, 4.28, Color(hex: 0x5C926A))
            case 5: (15.7, 3.35, Color(hex: 0xDFC28C))
            case 2.5: (11.8, 2.6, Color(hex: 0xB8442E))
            default: (8.75, 2.2, Color(hex: 0x96959A))
            }
        }
        let depth = shapes.reduce(CGFloat.zero) { $0 + $1.rim }
        let fit = 21 / max(21, depth)
        var edge: CGFloat = 48.4
        return shapes.map { shape in
            let thickness = shape.rim * fit
            defer { edge += thickness }
            return Disc(x: edge + thickness / 2, width: thickness + shape.height * 0.151,
                        height: shape.height, colour: shape.colour)
        }
    }

    struct Paint {
        let bar, plate, handle, bell: Image
        init?() {
            guard let sheet = UIImage(named: "RestIron")?.cgImage else { return nil }
            func crop(_ x: Int, _ y: Int, _ width: Int, _ height: Int) -> Image? {
                sheet.cropping(to: CGRect(x: x, y: y, width: width, height: height))
                    .map { Image(decorative: $0, scale: 1).interpolation(.high) }
            }
            guard let bar = crop(50, 166, 1436, 53), let plate = crop(136, 386, 180, 544),
                  let handle = crop(767, 166, 422, 53), let bell = crop(773, 488, 688, 412) else { return nil }
            (self.bar, self.plate, self.handle, self.bell) = (bar, plate, handle, bell)
        }
    }
    static let paint = Paint()

    var body: some View {
        Canvas { context, size in
            guard let paint = Self.paint else { return }
            let scale = size.width / (wide ? 398 : 201)
            context.scaleBy(x: scale, y: scale)
            if bells == 0 {
                context.translateBy(x: wide ? 207 : 110, y: wide ? 244 : 255.3)
                context.rotate(by: .radians(-0.073))
                if wide { context.scaleBy(x: 1.1, y: 1.1) }
                barbell(context, paint)
            } else {
                context.translateBy(x: wide ? 205 : 106, y: wide ? 229 : 243)
                if wide { context.scaleBy(x: 1.11, y: 1.11) }
                if bells == 1 {
                    bell(context, paint, 1, 1, -0.162, 1.08)
                } else {
                    bell(context, paint, -17.4, -3.1, -0.194, 0.94)
                    bell(context, paint, 18.72, 4.58, 0.13, 1.057)
                }
            }
        }
        .colorMultiply(RestPortrait.sunlight(light))
    }

    private func bell(_ original: GraphicsContext, _ paint: Paint, _ x: CGFloat, _ y: CGFloat, _ angle: Double, _ scale: CGFloat) {
        var g = original
        g.translateBy(x: x, y: y)
        g.rotate(by: .radians(angle))
        g.scaleBy(x: scale, y: scale)
        g.groundShadow(x: 4, y: 10.83, width: 44, height: 6.4, strength: 0.52)
        g.groundShadow(x: 1, y: 10.25, width: 38, height: 3.8, strength: 0.55)
        for x in [-10.6, 11.6] {
            g.groundShadow(x: x, y: 10, width: 15, height: 3.2, strength: 0.94)
        }
        g.draw(paint.bell, in: CGRect(x: -17.3, y: -10.37, width: 34.6, height: 20.74))
    }

    private func barbell(_ original: GraphicsContext, _ paint: Paint) {
        let g = original
        let discs = Self.sleeve(plates)
        let radius = (discs.first?.height ?? 4.56) / 2
        let bar = CGRect(x: -72, y: -radius - 2.6, width: 144, height: 5.3)
        g.groundShadow(x: radius * 0.37, y: radius * 0.085, width: 150, height: 2.2 + radius * 0.242, strength: 0.63)
        for side: CGFloat in [-1, 1] {
            if let last = discs.last {
                let middle = (48.4 + last.x) / 2
                g.groundShadow(x: side * middle + 6, y: 1.75, width: 22 + last.x - 48.4, height: 6.36, strength: 0.6)
                for disc in discs where disc.height == radius * 2 {
                    g.groundShadow(x: side * disc.x, y: -0.14, width: disc.width * 1.4, height: 2, strength: 0.94)
                }
            } else {
                g.groundShadow(x: side * 58, y: 0, width: 30, height: 2, strength: 0.79)
            }
        }
        g.draw(paint.bar, in: bar)
        for side: CGFloat in [-1, 1] {
            // On the far end the inner disc is the one facing us.
            let order = side < 0 ? discs : Array(discs.reversed())
            for disc in order {
                let x = side * disc.x, h = disc.height, w = disc.width
                g.draw(paint.plate, in: CGRect(x: x - w / 2, y: -radius - h / 2, width: w, height: h))
                let stripe = Path { p in
                    p.move(to: CGPoint(x: x + 0.005 * w, y: -radius - 0.488 * h))
                    p.addCurve(to: CGPoint(x: x + 0.039 * w, y: -radius + 0.487 * h),
                               control1: CGPoint(x: x + 0.386 * w, y: -radius - 0.428 * h),
                               control2: CGPoint(x: x + 0.397 * w, y: -radius + 0.411 * h))
                }
                g.stroke(stripe, with: .color(disc.colour.opacity(0.52)), lineWidth: 0.134 * w)
            }
            guard let face = order.last else { continue }
            let hole = side * face.x - face.width * 0.273
            let height = max(2.02, face.height * 0.083)
            g.fill(Path(ellipseIn: CGRect(x: hole - 0.82, y: -radius - height / 2, width: 1.64, height: height)),
                   with: .color(Color(hex: 0x221918)))
            var shaft = g
            let start: CGFloat = side < 0 ? -72 : 0
            shaft.clip(to: Path(CGRect(x: start, y: -radius - 2, width: hole - start, height: 4)))
            if side < 0 {
                shaft.draw(paint.bar, in: bar)
            } else {
                shaft.draw(paint.handle, in: CGRect(x: 0, y: bar.minY, width: hole + 0.5, height: bar.height))
            }
        }
    }
}
