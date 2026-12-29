// CoreGraphics and ImageIO exist only on Apple platforms; the Linux
// toolchain that builds the server tests has neither.
#if canImport(CoreGraphics) && canImport(ImageIO)
import CoreGraphics
import Foundation
import ImageIO
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

/// TestFlight 13 Oct (build 3596): the pouch had shrunk to a strip under its
/// count, about two-thirds the height of the item beside it. Ollie chose the
/// pre-7 Oct look on 14 Oct: the pouch drawn large, beside its count. This
/// compares what the player sees, the pouch's visible pixels in the frame
/// `InventoryBadgeLayout` gives it, against a neighbouring item's.
@Suite("Kinetics pouch size beside other items")
struct KineticsPouchSizeTests {
    static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// `PhoneInventoryScreen`'s slot on an iPhone 17 Pro and its call site's
    /// art scale (see `InventoryBadgeLayoutTests`).
    static let slot = (width: 82.7, height: 55.8)
    static let artScale = 1.3
    /// `ItemSlotArtwork` draws an item's visible pixels across 80% of the
    /// slot's shorter side (`insetFraction` 0.10 each side).
    static let neighbour = min(slot.width, slot.height) * 0.8

    /// The longer side of the picture's visible pixels (alpha above
    /// `ItemSlotBounds.alphaThreshold`, 16) as a fraction of its square canvas.
    static func visibleFraction(_ asset: String) throws -> Double {
        let url = repoRoot.appendingPathComponent("app/sources/Shared/KineticsAssets.xcassets/\(asset).imageset/\(asset).png")
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil), "missing \(url.path)")
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = try #require(CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        var minX = width, maxX = -1, minY = height, maxY = -1
        for y in 0..<height {
            for x in 0..<width where pixels[(y * width + x) * 4 + 3] > 16 {
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        #expect(width == height, "\(asset) is drawn scaledToFit into a square frame")
        return Double(max(maxX - minX + 1, maxY - minY + 1)) / Double(max(width, height))
    }

    /// The full and overflowing pouches (60 coins up), at the widest counts
    /// they show. Smaller balances draw a coin, a pile or a light pouch with
    /// wide transparent margins, so the stack visibly grows as it fills.
    @Test("a full pouch is drawn nearly as large as the item beside it")
    func pouchMatchesNeighbour() throws {
        for balance: Int64 in [60, 132, 249, 2547, 4444, 9999, 10_000, 444_444, 999_999] {
            let stage = KineticsInventoryStage(balance: balance)
            let text = InventoryQuantity.text(balance)
            let badge = InventoryBadgeLayout.badgeSize(text: text)
            let frames = InventoryBadgeLayout.layout(
                slotWidth: Self.slot.width, slotHeight: Self.slot.height,
                artScale: Self.artScale, relativeWidth: stage.relativeWidth,
                badgeWidth: badge.width, badgeHeight: badge.height)
            let visible = frames.art.width * (try Self.visibleFraction(stage.assetName))
            // The widest four-digit count ("4444") leaves about 89%; the
            // 13 Oct report was 68%.
            #expect(visible >= Self.neighbour * 0.85,
                    "\(text): pouch \(visible)pt beside a \(Self.neighbour)pt item")
            #expect(!frames.art.intersects(frames.badge), "\(text): the pouch runs under its count")
        }
    }
}
#endif
