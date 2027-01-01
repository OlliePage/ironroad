import Foundation
import CoreGraphics
import ImageIO
import IronroadCore
import UIKit

/// Display-only layers, bundled with the extension. Decode a strip at a time
/// and give WidgetKit one small image, even for a completely dressed traveller.
struct WidgetGear {
    private struct Strip: Decodable {
        let slot: String
        let x, y, width, height: Int
        let offsets: [String: Int]
    }

    private let directory: URL
    private let strips: [String: Strip]

    init?(directory: URL) {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("index.json")),
              let strips = try? JSONDecoder().decode([String: Strip].self, from: data) else { return nil }
        self.directory = directory
        self.strips = strips
    }

    static let bundled = Bundle.main.resourceURL.flatMap { WidgetGear(directory: $0.appendingPathComponent("WidgetGear")) }

    func render(_ traveller: OwnBody, worn: [String: String]) -> CGImage? {
        let build = traveller.frontPortrait
        guard let body = UIImage(named: build)?.cgImage,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let canvas = CGContext(data: nil, width: 352, height: 512, bitsPerComponent: 8,
                                     bytesPerRow: 0, space: space,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }

        func draw(_ slot: WornSlot) -> Bool {
            guard let id = worn[slot.rawValue] else { return true }
            // Resolve through the bundled index before constructing a file URL.
            guard let strip = strips[id], strip.slot == slot.rawValue, let offset = strip.offsets[build],
                  let source = CGImageSourceCreateWithURL(directory.appendingPathComponent(id + ".png") as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                  let layer = image.cropping(to: CGRect(x: offset * strip.width, y: 0,
                                                        width: strip.width, height: strip.height)) else { return false }
            canvas.draw(layer, in: CGRect(x: strip.x, y: canvas.height - strip.y - strip.height,
                                          width: strip.width, height: strip.height))
            return true
        }

        // The linen wrap and bare calves would otherwise show through the
        // gaps between the trouser legs. Keep the hands and exposed ankles.
        canvas.saveGState()
        canvas.addRect(CGRect(x: 0, y: 0, width: 352, height: 512))
        if let legs = worn["legs"] {
            let hem = ["leather_leggings", "fellrunners_breeches", "heather_kilt"].contains(legs) ? 330 : 410
            canvas.addRect(CGRect(x: 114, y: 212, width: 124, height: 72))
            canvas.addRect(CGRect(x: 0, y: 500 - hem, width: 352, height: hem - 288))
        }
        if let feet = worn["feet"], feet != "rope_sandals" {
            canvas.addRect(CGRect(x: 0, y: 0, width: 352, height: 52))
        }
        canvas.clip(using: .evenOdd)
        canvas.draw(body, in: CGRect(x: 20, y: 12, width: 312, height: 488))
        canvas.restoreGState()
        // Grow the clothes with the muscles. The sash crosses the waist.
        // Other capes hang behind the shoulders. Keep the weapon and grip fixed.
        let sash = worn["cape"] == "ironbelly_sash"
        guard draw(.legs), draw(.feet), draw(.body), (!sash || draw(.cape)),
              let dressed = canvas.makeImage(),
              let fitted = FrontPhysique.fit(dressed, to: traveller, inset: CGPoint(x: 20, y: 12)) else { return nil }
        if fitted !== dressed {
            canvas.setBlendMode(.copy)
            canvas.draw(fitted, in: CGRect(x: 0, y: 0, width: canvas.width, height: canvas.height))
        }
        canvas.setBlendMode(.destinationOver)
        guard sash || draw(.cape) else { return nil }
        canvas.setBlendMode(.normal)
        guard draw(.neck), draw(.head), draw(.weapon), draw(.hands), draw(.ring), draw(.shield) else { return nil }
        return canvas.makeImage()
    }
}
