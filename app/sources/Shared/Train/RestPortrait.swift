import IronroadCore
import SwiftUI

/// The seated paintings share one silhouette. Only use them when the whole
/// outfit fits. All other outfits keep the growing, layered traveller.
struct RestPortrait: View {
    let frame: CGRect
    let light: Double
    private let figure: Image
    private let standing: Bool

    // The clock changes the light continuously. Keep just the last daylight
    // figure, keyed by the complete build and kit, not by the time or layout.
    private static var last: (actor: OwnBody, standing: Bool, image: CGImage)?

    init?(_ actor: OwnBody?, wide: Bool, standing: Bool, light: Double) {
        let wearer = actor ?? OwnBody(levels: [:])
        let available: [WornSlot: ItemID] = standing ? [:] : [
            .body: "plate_cuirass", .legs: "leather_leggings", .feet: "wooden_heeled_boots"
        ]
        for slot in [WornSlot.head, .neck, .hands, .body, .legs, .feet, .cape] {
            if let item = wearer.worn[slot], available[slot] != item { return nil }
        }
        self.standing = standing
        self.light = light
        if standing {
            let height: CGFloat = wide ? 115 : 87
            frame = CGRect(x: wide ? 255 : 88, y: wide ? 138 : 151, width: height * 992 / 1586, height: height)
        } else {
            let width: CGFloat = wide ? 65 : 50.5
            frame = CGRect(x: wide ? 291 : 141.1, y: wide ? 154 : 156.05, width: width, height: width * 4 / 3)
        }
        if let last = Self.last, last.actor == wearer, last.standing == standing {
            figure = Image(decorative: last.image, scale: 1).interpolation(.high)
        } else {
            guard let image = Self.paint(wearer, standing: standing) else { return nil }
            Self.last = (wearer, standing, image)
            figure = Image(decorative: image, scale: 1).interpolation(.high)
        }
    }

    var body: some View {
        Canvas { context, size in
            if standing {
                context.groundShadow(x: size.width * 0.52, y: size.height * 0.965,
                                     width: size.width, height: size.height * 0.064, strength: 0.78)
            } else {
                var shadow = context
                shadow.scaleBy(x: size.width / 1086, y: size.height / 1448)
                shadow.groundShadow(x: 790, y: 1318, width: 1129, height: 215, strength: 0.53)
            }
            context.draw(figure, in: CGRect(origin: .zero, size: size))
        }
        .colorMultiply(Self.sunlight(light))
    }

    private static func paint(_ actor: OwnBody, standing: Bool) -> CGImage? {
        guard let linen = UIImage(named: standing ? "RestStretch" : "RestSeated")?.cgImage else { return nil }
        let chest = actor.worn[.body] != nil, legs = actor.worn[.legs] != nil, feet = actor.worn[.feet] != nil
        #if os(watchOS)
        // watch-training.swift has already reduced the seated paintings to
        // 240 × 320. The masks and muscle landmarks use the master's coordinates.
        let width = linen.width, height = linen.height
        let rect = CGRect(x: 0, y: 0, width: 1086, height: 1448)
        #else
        let width = linen.width / 2, height = linen.height / 2
        let rect = CGRect(x: 0, y: 0, width: linen.width, height: linen.height)
        #endif
        guard let canvas = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let scaleX = Double(width) / Double(rect.width), scaleY = Double(height) / Double(rect.height)
        canvas.scaleBy(x: scaleX, y: scaleY)
        canvas.interpolationQuality = .high
        if chest || legs || feet {
            guard let fitted = UIImage(named: "RestFitted")?.cgImage else { return nil }
            canvas.draw(legs ? fitted : linen, in: rect)
            // Replace the entire area, including transparent pixels around boots.
            // Fit first, then grow the cloth and the wearer together.
            canvas.setBlendMode(.copy)
            func replace(_ area: Path, with image: CGImage) {
                canvas.saveGState()
                let flip = CGAffineTransform(translationX: 0, y: rect.height).scaledBy(x: 1, y: -1)
                canvas.addPath(area.applying(flip).cgPath)
                canvas.clip()
                canvas.draw(image, in: rect)
                canvas.restoreGState()
            }
            if chest != legs { replace(upper, with: chest ? fitted : linen) }
            if feet != legs { replace(shoes, with: feet ? fitted : linen) }
            if chest { replace(face, with: linen) }
        } else {
            canvas.draw(linen, in: rect)
        }
        guard let painting = canvas.makeImage() else { return nil }
        // The original paintings already show a trained adult. Contract at
        // low stages and expand at high stages, tapering each edge to zero.
        let points = (standing ? stretch : seated).map { point in
            let amount = actor.growth(point.skill) - 0.60
            return (point, amount * point.dx, amount * point.dy)
        }
        return PhysiqueRaster.warp(painting, step: 4) { x, y in
            let px = x / scaleX, py = y / scaleY
            var sx = x, sy = y
            for (point, dx, dy) in points {
                let u = (px - point.x) / point.rx, v = (py - point.y) / point.ry
                let fade = 1 - u * u - v * v
                guard fade > 0 else { continue }
                sx -= dx * fade * fade * scaleX
                sy -= dy * fade * fade * scaleY
            }
            return (sx, sy)
        }
    }

    // Edge, area of influence and outward displacement in the source art.
    // Opposite sides of the same arm belong to different lifting skills.
    // Leave the head, hands, stone contact and soles in their original places.
    private typealias Edge = (skill: Skill, x: Double, y: Double, rx: Double, ry: Double, dx: Double, dy: Double)
    private static let seated: [Edge] = [
        (.shoulders, 401, 442, 90, 79, -36, -8), (.shoulders, 584, 420, 126, 133, -50, -10),
        (.shoulders, 724, 308, 105, 98, 7, -47),
        (.back, 850, 428, 183, 190, 69, -12), (.chest, 540, 500, 89, 104, -20, 23),
        (.biceps, 355, 547, 86, 97, -31, -16), (.biceps, 566, 552, 99, 109, -37, -19),
        (.triceps, 478, 575, 83, 87, 28, 16), (.triceps, 696, 574, 103, 116, 37, 19),
        (.forearms, 311, 600, 78, 83, -19, -27), (.forearms, 442, 648, 101, 73, -10, -31),
        (.forearms, 465, 729, 104, 74, 8, 23),
        (.core, 931, 602, 140, 135, 42, 0), (.core, 659, 653, 84, 88, -24, 0),
        (.glutes, 959, 798, 155, 95, 54, 0), (.quads, 598, 740, 192, 120, -10, -44),
        (.hamstrings, 661, 919, 193, 112, 0, 42),
        (.calves, 145, 996, 97, 114, -35, 0), (.calves, 279, 994, 98, 123, 34, 0),
        (.calves, 418, 1015, 99, 118, -37, 0), (.calves, 558, 1003, 102, 126, 37, 0)
    ]
    private static let stretch: [Edge] = [
        (.shoulders, 187, 344, 104, 112, -51, -5), (.shoulders, 294, 291, 105, 70, 0, -31),
        (.back, 212, 463, 146, 126, -60, 0), (.chest, 444, 446, 121, 105, 52, 7),
        (.biceps, 413, 300, 108, 87, 0, -42), (.triceps, 388, 408, 118, 85, 0, 38),
        (.forearms, 586, 298, 117, 88, 0, -34), (.forearms, 593, 420, 103, 87, 0, 34),
        (.core, 448, 560, 131, 110, 34, 0), (.core, 258, 559, 107, 110, -27, 0),
        (.glutes, 228, 736, 146, 169, -56, 0), (.quads, 492, 846, 171, 215, 75, 0),
        (.hamstrings, 206, 914, 150, 169, -61, 0),
        (.calves, 151, 1206, 92, 156, -35, 0), (.calves, 251, 1211, 86, 144, 32, 0),
        (.calves, 310, 1200, 84, 144, -30, 0), (.calves, 435, 1200, 96, 155, 37, 0)
    ]

    static func sunlight(_ light: Double) -> Color {
        let tint = OwnBodyArt.night.map { $0 + (1 - $0) * min(1, max(0, light)) }
        return Color(red: tint[0], green: tint[1], blue: tint[2])
    }

    // The forearms, hem and hairline in the original 1086 × 1448 paintings.
    private static let upper = Path { path in
        path.addLines([.zero, CGPoint(x: 1086, y: 0), CGPoint(x: 1086, y: 690),
                       CGPoint(x: 980, y: 690), CGPoint(x: 954, y: 688)])
        path.addQuadCurve(to: CGPoint(x: 840, y: 708), control: CGPoint(x: 900, y: 698))
        path.addLine(to: CGPoint(x: 789, y: 716))
        path.addLine(to: CGPoint(x: 735, y: 706))
        path.addLine(to: CGPoint(x: 678, y: 697))
        path.addQuadCurve(to: CGPoint(x: 619, y: 709), control: CGPoint(x: 650, y: 696))
        for (x, y) in [(535, 698), (424, 718), (356, 714), (299, 678), (166, 651), (0, 647)] {
            path.addLine(to: CGPoint(x: x, y: y))
        }
        path.closeSubpath()
    }
    private static let shoes = Path { path in
        path.addLines([CGPoint(x: 0, y: 1041), CGPoint(x: 100, y: 1041), CGPoint(x: 255, y: 1058),
                       CGPoint(x: 329, y: 1100), CGPoint(x: 378, y: 1105)])
        path.addQuadCurve(to: CGPoint(x: 594, y: 1103), control: CGPoint(x: 470, y: 1116))
        for (x, y) in [(707, 1140), (815, 1190), (956, 1310), (1086, 1327), (1086, 1448), (0, 1448)] {
            path.addLine(to: CGPoint(x: x, y: y))
        }
        path.closeSubpath()
    }
    private static let face = Path { path in
        path.addLines([.zero, CGPoint(x: 1086, y: 0), CGPoint(x: 1086, y: 265), CGPoint(x: 625, y: 265)])
        path.addQuadCurve(to: CGPoint(x: 462, y: 379), control: CGPoint(x: 542, y: 296))
        path.addLine(to: CGPoint(x: 310, y: 416))
        path.addLine(to: CGPoint(x: 0, y: 416))
        path.closeSubpath()
    }
}

extension GraphicsContext {
    func groundShadow(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, strength: Double) {
        var shadow = self
        shadow.translateBy(x: x, y: y)
        shadow.scaleBy(x: width / 2, y: height / 2)
        let soil = Color(red: 0.11, green: 0.06, blue: 0.055)
        let gradient = Gradient(colors: [soil.opacity(strength), soil.opacity(strength * 0.65), .clear])
        shadow.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
                    with: .radialGradient(gradient, center: .zero, startRadius: 0, endRadius: 1))
    }
}
