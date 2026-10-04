import CoreGraphics
import Foundation
import SwiftUI
import UIKit

/// Where an item's visible pixels sit inside its source picture. The pictures
/// carry very different amounts of transparent margin (a Lesser Lamp fills
/// 59% of its canvas, a Greater Lamp 92%), so fitting the whole picture to a
/// slot made some items look tiny.
enum ItemSlotBounds {
    /// A pixel counts as visible above this alpha, so faint glow and
    /// anti-aliasing fringes do not stretch the box.
    static let alphaThreshold: UInt8 = 16

    /// The bounding box of visible pixels, in the image's own pixel
    /// coordinates (origin top-left). An image with none is returned whole.
    static func visibleRect(of image: CGImage) -> CGRect {
        let width = image.width, height = image.height
        let whole = CGRect(x: 0, y: 0, width: width, height: height)
        guard width > 0, height > 0 else { return whole }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: whole)
            return true
        }
        guard drawn else { return whole }
        var minX = width, maxX = -1, minY = height, maxY = -1
        for y in 0..<height {
            let row = y * width * 4
            for x in 0..<width where pixels[row + x * 4 + 3] > alphaThreshold {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                maxY = y
            }
        }
        guard maxX >= 0 else { return whole }
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }
}

/// Measured once per picture per launch; the scan reads every pixel.
private final class ItemSlotArtCache: @unchecked Sendable {
    static let shared = ItemSlotArtCache()
    private let lock = NSLock()
    private var cropped: [String: CGImage?] = [:]

    func art(named name: String) -> CGImage? {
        lock.lock(); defer { lock.unlock() }
        if let hit = cropped[name] { return hit }
        var result: CGImage?
        if let source = UIImage(named: name)?.cgImage {
            result = source.cropping(to: ItemSlotBounds.visibleRect(of: source)) ?? source
        }
        cropped[name] = result
        return result
    }
}

/// Draws an item trimmed to its visible bounds, centred in a square as wide
/// as the slot's shorter side less one inset on each side, so the longer
/// visible side of every item is the same length whatever its aspect (slots
/// are landscape on the phone, so a wide lamp would otherwise outgrow a tall
/// axe). Inventory slots only; reveal and detail screens keep the
/// full picture so the lamp grades differ in size there on purpose.
struct ItemSlotArtwork: View {
    /// The visible item spans about 80% of the slot's shorter side.
    static let insetFraction: CGFloat = 0.10

    let assetName: String
    var interpolation: Image.Interpolation = .high

    var body: some View {
        GeometryReader { proxy in
            if let art = ItemSlotArtCache.shared.art(named: assetName) {
                let shorter = min(proxy.size.width, proxy.size.height)
                let side = shorter * (1 - 2 * Self.insetFraction)
                Image(decorative: art, scale: 1)
                    .resizable()
                    .interpolation(interpolation)
                    .scaledToFit()
                    .frame(width: side, height: side)
                    .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
            }
        }
        .accessibilityHidden(true)
    }
}

/// An item trimmed to its visible pixels and fitted to the frame with no
/// inset, for compositions laid out against the item's own bounds (the lamp
/// ritual's hero is placed by the trimmed lamp in the approved render).
struct ItemTrimmedArtwork: View {
    let assetName: String

    var body: some View {
        if let art = ItemSlotArtCache.shared.art(named: assetName) {
            Image(decorative: art, scale: 1).resizable().interpolation(.high).scaledToFit()
        }
    }
}
