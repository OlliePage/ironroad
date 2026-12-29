import CoreGraphics
import Testing

@testable import Ironroad

@Suite("Item slot bounds")
struct ItemSlotBoundsTests {
    /// Transparent canvas with one block of the given alpha. `block` is in
    /// top-left pixel coordinates, like the function under test.
    private func image(width: Int, height: Int, block: CGRect?, alpha: CGFloat = 1) throws -> CGImage {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        if let block {
            context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: alpha))
            // CGContext's y axis points up; flip so the test speaks top-left.
            context.fill(CGRect(x: block.minX, y: CGFloat(height) - block.maxY,
                                width: block.width, height: block.height))
        }
        return try #require(context.makeImage())
    }

    @Test func offCentreBlockIsFoundWhereItSits() throws {
        let block = CGRect(x: 10, y: 3, width: 7, height: 4)
        let found = ItemSlotBounds.visibleRect(of: try image(width: 40, height: 30, block: block))
        #expect(found == block)
    }

    @Test func fullyTransparentImageReturnsTheWholeImage() throws {
        let found = ItemSlotBounds.visibleRect(of: try image(width: 12, height: 9, block: nil))
        #expect(found == CGRect(x: 0, y: 0, width: 12, height: 9))
    }

    @Test func fullyOpaqueImageReturnsTheWholeImage() throws {
        let whole = CGRect(x: 0, y: 0, width: 12, height: 9)
        let found = ItemSlotBounds.visibleRect(of: try image(width: 12, height: 9, block: whole))
        #expect(found == whole)
    }

    @Test func faintPixelsAtOrBelowTheThresholdDoNotCount() throws {
        let block = CGRect(x: 5, y: 5, width: 3, height: 3)
        // 16/255 is the cut-off: exactly at it is invisible, one step above is not.
        let faint = ItemSlotBounds.visibleRect(
            of: try image(width: 20, height: 20, block: block, alpha: 16.0 / 255))
        #expect(faint == CGRect(x: 0, y: 0, width: 20, height: 20))
        let visible = ItemSlotBounds.visibleRect(
            of: try image(width: 20, height: 20, block: block, alpha: 17.0 / 255))
        #expect(visible == block)
    }
}
