import SwiftUI
import UIKit

/// The forge's pictures, cut and lit from the art already in the app: the room
/// as it looks lit from the anvil, and hot and dark copies of the metal.
struct ForgeArt: @unchecked Sendable {
    let room, litRoom: Image
    let metal, hotMetal: [Image]
    let hammer, darkHammer, hotHammer, face, darkFace, hotFace: Image
    let coin, coinEdge, coinRim, coinRed, coinHot, coinGlow, pouch: Image
    let hot, orange, white, smoke, shadow: Image

    /// What is not on the screen until the forging starts.
    var heldBack: [Image] {
        metal + hotMetal + [litRoom, hammer, darkHammer, hotHammer, face, darkFace, hotFace, coin, coinEdge, coinRim, coinRed,
                            coinHot, coinGlow, pouch, white, smoke, shadow]
    }

    /// Made once. It takes a moment, so the screen starts it off the main thread.
    static let shared = ForgeArt()

    private init() {
        let plate = Self.ready("KineticsForgeDie")
        room = Image(uiImage: plate)
        litRoom = Image(uiImage: Self.lit(plate))

        let atlas = UIImage(named: "KineticsMoltenStages") ?? UIImage()
        let stages = (0..<3).map { stage in
            Self.draw(CGSize(width: 400, height: 400)) { _ in
                atlas.draw(in: CGRect(x: -400 * CGFloat(stage), y: 0, width: 1200, height: 400))
            }
        }
        metal = stages.map(Image.init(uiImage:))
        hotMetal = stages.map { Image(uiImage: Self.tint($0, .init(red: 1, green: 0.933, blue: 0.667, alpha: 0.78))) }

        let body = Self.ready("KineticsForgeHammerBody")
        hammer = Image(uiImage: body)
        darkHammer = Image(uiImage: Self.tint(body, .init(red: 0.031, green: 0.024, blue: 0.016, alpha: 0.62)))
        // Lit from below, by the metal it is about to hit.
        let glowing = Self.tint(body, .init(red: 1, green: 0.604, blue: 0.208, alpha: 1), .multiply)
        hotHammer = Image(uiImage: Self.draw(glowing.size) { context in
            glowing.draw(at: .zero)
            context.setBlendMode(.destinationIn)
            Self.fade(context, [(0, .clear), (1, .black)]) {
                context.drawLinearGradient($0, start: CGPoint(x: 0, y: glowing.size.height * 0.38),
                                           end: CGPoint(x: 0, y: glowing.size.height * 0.8),
                                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
        })
        let front = Self.ready("KineticsForgeHammerFace")
        face = Image(uiImage: front)
        darkFace = Image(uiImage: Self.tint(front, .init(red: 0.031, green: 0.024, blue: 0.016, alpha: 0.45)))
        hotFace = Image(uiImage: Self.tint(front, .init(red: 1, green: 0.745, blue: 0.353, alpha: 0.75)))

        // The front of the coin alone, trued to a circle.
        let whole = UIImage(named: "KineticCoin") ?? UIImage()
        let disc = Self.draw(CGSize(width: 384, height: 384)) { context in
            context.addEllipse(in: CGRect(x: 1.5, y: 1.5, width: 381, height: 381))
            context.clip()
            let x = 384 / 978.0, y = 384 / 1038.0
            whole.draw(in: CGRect(x: -98 * x, y: -84 * y, width: 1254 * x, height: 1254 * y))
        }
        coin = Image(uiImage: disc)
        coinEdge = Image(uiImage: Self.tint(disc, .init(red: 0.541, green: 0.325, blue: 0.071, alpha: 1)))
        coinRim = Image(uiImage: Self.tint(disc, .init(red: 0.373, green: 0.216, blue: 0.043, alpha: 1)))
        coinRed = Image(uiImage: Self.tint(disc, .init(red: 1, green: 0.541, blue: 0.141, alpha: 1), .multiply))
        coinHot = Image(uiImage: Self.tint(disc, .init(red: 1, green: 0.941, blue: 0.725, alpha: 0.9)))
        coinGlow = Image("KineticsForgeCoinGlow")

        let full = UIImage(named: "KineticsFullPouch") ?? UIImage()
        pouch = Image(uiImage: Self.draw(CGSize(width: 420, height: 418)) { _ in
            let scale = 420 / 1033.0
            full.draw(in: CGRect(x: -112 * scale, y: -136 * scale, width: 1254 * scale, height: 1254 * scale))
        })

        hot = Self.glow([(0, 1, 0.98, 0.882, 1), (0.18, 1, 0.871, 0.51, 0.85), (0.45, 1, 0.549, 0.157, 0.32), (1, 1, 0.353, 0.039, 0)])
        orange = Self.glow([(0, 1, 0.667, 0.275, 0.8), (0.4, 1, 0.431, 0.098, 0.3), (1, 1, 0.275, 0, 0)])
        white = Self.glow([(0, 1, 1, 0.961, 1), (0.3, 1, 0.957, 0.784, 0.8), (1, 1, 0.784, 0.392, 0)])
        smoke = Self.glow([(0, 0.588, 0.529, 0.451, 0.5), (1, 0.471, 0.412, 0.353, 0)])
        shadow = Self.glow([(0, 0, 0, 0, 0.85), (0.5, 0, 0, 0, 0.45), (1, 0, 0, 0, 0)])
    }

    /// Unpacked here rather than on the first frame that shows it.
    private static func ready(_ name: String) -> UIImage {
        let image = UIImage(named: name) ?? UIImage()
        return image.preparingForDisplay() ?? image
    }

    private static func draw(_ size: CGSize, _ actions: (CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: CGSize(width: max(1, size.width), height: max(1, size.height)), format: format)
            .image { actions($0.cgContext) }
    }

    private static func tint(_ image: UIImage, _ colour: UIColor, _ mode: CGBlendMode = .sourceAtop) -> UIImage {
        draw(image.size) { context in
            let whole = CGRect(origin: .zero, size: image.size)
            image.draw(in: whole)
            context.setBlendMode(mode)
            context.setFillColor(colour.cgColor)
            context.fill(whole)
            if mode != .sourceAtop { image.draw(in: whole, blendMode: .destinationIn, alpha: 1) }
        }
    }

    private static func lit(_ plate: UIImage) -> UIImage {
        let warm = draw(plate.size) { context in
            let whole = CGRect(origin: .zero, size: plate.size)
            plate.draw(in: whole)
            context.setBlendMode(.multiply)
            context.setFillColor(red: 1, green: 0.722, blue: 0.404, alpha: 1)
            context.fill(whole)
        }
        return draw(plate.size) { context in
            warm.draw(at: .zero)
            warm.draw(at: .zero, blendMode: .plusLighter, alpha: 0.8)
            context.setBlendMode(.destinationIn)
            context.translateBy(x: plate.size.width / 2, y: plate.size.height * 965 / 1536)
            context.scaleBy(x: 1, y: 0.92)
            let reach = plate.size.width / 1024
            fade(context, [(0, .black), (0.35, .black.withAlphaComponent(0.72)), (0.7, .black.withAlphaComponent(0.25)), (1, .clear)]) {
                context.drawRadialGradient($0, startCenter: .zero, startRadius: 20 * reach, endCenter: .zero, endRadius: 640 * reach,
                                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
        }
    }

    private static func fade(_ context: CGContext, _ stops: [(CGFloat, UIColor)], _ draw: (CGGradient) -> Void) {
        guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                        colors: stops.map(\.1.cgColor) as CFArray, locations: stops.map(\.0)) else { return }
        draw(gradient)
    }

    private static func glow(_ stops: [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)]) -> Image {
        Image(uiImage: draw(CGSize(width: 192, height: 192)) { context in
            fade(context, stops.map { ($0.0, UIColor(red: $0.1, green: $0.2, blue: $0.3, alpha: $0.4)) }) {
                context.drawRadialGradient($0, startCenter: CGPoint(x: 96, y: 96), startRadius: 0,
                                           endCenter: CGPoint(x: 96, y: 96), endRadius: 96, options: [])
            }
        })
    }
}
