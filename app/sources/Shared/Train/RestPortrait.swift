import IronroadCore
import SwiftUI

/// The seated paintings share one silhouette. Only use them when the whole
/// outfit fits. All other outfits keep the growing, layered traveller.
struct RestPortrait: View {
    let frame: CGRect
    let light: Double
    private let plain: Image
    private let fitted: Image?
    private let chest, legs, feet, standing: Bool

    init?(_ actor: OwnBody?, wide: Bool, standing: Bool, light: Double) {
        // Let RestRoadScene place the level-specific stretch at the same
        // anchor as equipped figures. Keep RestStretch for older art books.
        if standing {
            let name = wide ? "RestRoadWideStanding" : "RestRoadTallStanding"
            if OwnBodyArt.shipped.book?.pictures[name]?.contains(where: { $0.name == "whole" }) == true {
                return nil
            }
        }
        let worn = actor?.worn ?? [:]
        let available: [WornSlot: ItemID] = standing ? [:] : [
            .body: "plate_cuirass", .legs: "leather_leggings", .feet: "wooden_heeled_boots"
        ]
        for slot in [WornSlot.head, .neck, .hands, .body, .legs, .feet, .cape] {
            if let item = worn[slot], available[slot] != item { return nil }
        }
        chest = worn[.body] != nil
        legs = worn[.legs] != nil
        feet = worn[.feet] != nil
        self.standing = standing
        self.light = light
        if standing {
            let height: CGFloat = wide ? 115 : 87
            frame = CGRect(x: wide ? 255 : 88, y: wide ? 138 : 151, width: height * 992 / 1586, height: height)
        } else {
            let width: CGFloat = wide ? 65 : 50.5
            frame = CGRect(x: wide ? 291 : 141.1, y: wide ? 154 : 156.05, width: width, height: width * 4 / 3)
        }
        guard let linen = UIImage(named: standing ? "RestStretch" : "RestSeated") else { return nil }
        plain = Image(uiImage: linen).interpolation(.high)
        if chest || legs || feet {
            guard let clothed = UIImage(named: "RestFitted") else { return nil }
            fitted = Image(uiImage: clothed).interpolation(.high)
        } else {
            fitted = nil
        }
    }

    var body: some View {
        Canvas { context, size in
            let box = CGRect(origin: .zero, size: size)
            if standing {
                context.groundShadow(x: size.width * 0.52, y: size.height * 0.965,
                                     width: size.width, height: size.height * 0.064, strength: 0.78)
                context.draw(plain, in: box)
            } else {
                context.scaleBy(x: size.width / 1086, y: size.height / 1448)
                context.groundShadow(x: 790, y: 1318, width: 1129, height: 215, strength: 0.53)
                let rect = CGRect(x: 0, y: 0, width: 1086, height: 1448)
                guard let fitted else {
                    context.draw(plain, in: rect)
                    return
                }
                context.draw(legs ? fitted : plain, in: rect)
                // Replace the whole region, including the transparent space
                // outside the garment. Otherwise a boot can leave a second foot.
                context.blendMode = .copy
                func replace(_ area: Path, with image: Image) {
                    var part = context
                    part.clip(to: area)
                    part.draw(image, in: rect)
                }
                if chest != legs { replace(Self.upper, with: chest ? fitted : plain) }
                if feet != legs { replace(Self.shoes, with: feet ? fitted : plain) }
                if chest { replace(Self.face, with: plain) }
            }
        }
        .colorMultiply(Self.sunlight(light))
    }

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
