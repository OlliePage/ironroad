import SwiftUI
import Testing
@testable import Ironroad

/// The drawn thousands comma has to hang below the line the digits stand on.
/// Level with them, "1,745" reads as "1›745". Measured from rendered pixels,
/// on the phone and on the Watch, which share the drawing.
@MainActor
struct HouseCommaTests {
    /// The sizes figures are set in, smallest to largest.
    nonisolated static let sizes: [CGFloat] = [11, 13, 15, 17, 21, 25, 36]

    private static let renderScale: CGFloat = 8

    @Test("The comma's tail hangs two face pixels below the digits", arguments: sizes)
    func commaHangsBelowTheDigits(size: CGFloat) throws {
        let drawn = try Ink(IronroadStyle.numberText("1,745", size: size))
        let pixel = size / 16 * Self.renderScale
        let start = try Self.commaStart(size: size)
        let comma = start..<(start + 3 * pixel)

        let commaBottom = try #require(drawn.lowestRow { comma.contains($0) })
        let digitBottom = try #require(drawn.lowestRow { !comma.contains($0) })
        let drop = CGFloat(commaBottom - digitBottom) / pixel

        #expect(abs(drop - CGFloat(HouseComma.pixelsBelowBaseline)) < 0.4,
                "at \(size) pt the comma hangs \(drop) face pixels below the digits")
    }

    @Test("The drawn comma makes a figure no taller, no wider and no different", arguments: sizes)
    func figureKeepsItsSizeAndDigits(size: CGFloat) throws {
        for figure in ["1,745", "12,345,678", "1,745\n2,000"] {
            let drawn = try Ink(IronroadStyle.numberText(figure, size: size))
            let plain = try Ink(Text(verbatim: figure).font(IronroadStyle.houseFont(size: size)))

            #expect(drawn.height == plain.height, "\(figure) at \(size) pt")
            #expect(drawn.width == plain.width, "\(figure) at \(size) pt")
        }

        let drawn = try Ink(IronroadStyle.numberText("1,745", size: size))
        let plain = try Ink(Text(verbatim: "1,745").font(IronroadStyle.houseFont(size: size)))
        let pixel = size / 16 * Self.renderScale
        // Half a face pixel clear of the comma on each side, for soft edges.
        let start = try Self.commaStart(size: size)
        let comma = (start - 0.5 * pixel)..<(start + 3.5 * pixel)
        #expect(drawn.pixels { !comma.contains($0) } == plain.pixels { !comma.contains($0) },
                "the digits of 1,745 at \(size) pt")
    }

    /// The comma starts where the "1" before it ends, and advances three of
    /// the face's pixels.
    private static func commaStart(size: CGFloat) throws -> CGFloat {
        CGFloat(try Ink(Text(verbatim: "1").font(IronroadStyle.houseFont(size: size))).width)
    }

    /// Where a line of text put its ink.
    private struct Ink {
        let width: Int
        let height: Int
        private let alpha: [UInt8]

        @MainActor
        init(_ text: Text) throws {
            let renderer = ImageRenderer(content: text.foregroundStyle(.white).fixedSize())
            renderer.scale = HouseCommaTests.renderScale
            let image = try #require(renderer.cgImage)
            width = image.width
            height = image.height
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            let context = try #require(CGContext(
                data: &bytes, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            alpha = stride(from: 3, to: bytes.count, by: 4).map { bytes[$0] }
        }

        /// The lowest inked row, counted from the top, in the chosen columns.
        func lowestRow(in column: (CGFloat) -> Bool) -> Int? {
            (0..<height).last { row in
                (0..<width).contains { column(CGFloat($0)) && alpha[row * width + $0] > 127 }
            }
        }

        /// Which pixels are inked in the chosen columns.
        func pixels(in column: (CGFloat) -> Bool) -> [Int] {
            alpha.indices.filter { column(CGFloat($0 % width)) && alpha[$0] > 127 }
        }
    }
}
