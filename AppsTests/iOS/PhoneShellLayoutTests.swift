@testable import Ironroad
import SwiftUI
import Testing

@Suite("Connected phone panel")
@MainActor
struct PhoneShellLayoutTests {
    @Test("A real house-font heading crossing the viewport edge fades instead of ending at full opacity")
    func clippedHeadingFades() throws {
        func heading() -> some View {
            Text("LIFTING HISTORY").font(IronroadStyle.gameFont(size: 23))
                .foregroundStyle(.white).offset(y: 22)
                .frame(width: 260, height: 44, alignment: .topLeading).clipped()
        }
        let clipped = ImageRenderer(content: heading())
        let faded = ImageRenderer(content: heading().mask { PhonePanelViewportFade() })
        clipped.scale = 1
        faded.scale = 1
        let clippedInk = try alphaInk(#require(clipped.uiImage))
        let fadedInk = try alphaInk(#require(faded.uiImage))
        #expect(clippedInk > 0)
        #expect(fadedInk > 0)
        #expect(fadedInk < clippedInk * 0.9)
    }

    private func alphaInk(_ image: UIImage) throws -> Double {
        let pixels = try #require(image.cgImage)
        let width = pixels.width, height = pixels.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = try #require(CGContext(data: &bytes, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(pixels, in: CGRect(x: 0, y: 0, width: width, height: height))
        return stride(from: 3, to: bytes.count, by: 4).reduce(0) { $0 + Double(bytes[$1]) }
    }

    @Test("The outline contains the tab, connecting neck and panel on either rail", arguments: [true, false])
    func joinedOutline(_ top: Bool) {
        let size = CGSize(width: 390, height: 740)
        let tab = CGRect(x: 104, y: top ? 6 : 660, width: 88, height: 68)
        let panel = CGRect(x: 18, y: 87, width: 354, height: 560)
        let shape = PhoneConnectedPanelShape(source: tab, panel: panel, fromTop: top)
        let path = shape.path(in: CGRect(origin: .zero, size: size))
        #expect(path.contains(CGPoint(x: tab.midX, y: tab.midY)))
        #expect(path.contains(CGPoint(x: panel.midX, y: panel.midY)))
        #expect(path.contains(CGPoint(x: tab.midX, y: top ? 80 : 652)))
        #expect(!path.contains(CGPoint(x: 2, y: panel.midY)))
    }

    @Test("The well preserves both rails on different phones and expands for a fight", arguments: [CGSize(width: 375, height: 650), CGSize(width: 402, height: 756)])
    func wellBounds(_ size: CGSize) {
        let normal = PhoneShellOverlayLayout.wellFrame(in: size, inFight: false)
        let fight = PhoneShellOverlayLayout.wellFrame(in: size, inFight: true)
        #expect(normal.maxY <= size.height - PhoneShellOverlayLayout.bottomRailHeight)
        #expect(normal.minY >= PhoneShellOverlayLayout.topRailHeight)
        #expect(fight.minY == 0)
        #expect(fight.height > normal.height)
        #expect(fight.maxY == normal.maxY)
    }

    @Test("The approved parchment is bundled in the iPhone app")
    func bundledMap() {
        #expect(UIImage(named: "WorldMapParchment") != nil)
    }
}
