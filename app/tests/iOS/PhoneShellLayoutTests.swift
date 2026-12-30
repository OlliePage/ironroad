@testable import Ironroad
import SwiftUI
import Testing
import XCTest
import Vision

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
        let shape = PhoneConnectedPanelShape(source: tab, panel: panel, edge: top ? .top : .bottom)
        let path = shape.path(in: CGRect(origin: .zero, size: size))
        #expect(path.contains(CGPoint(x: tab.midX, y: tab.midY)))
        #expect(path.contains(CGPoint(x: panel.midX, y: panel.midY)))
        #expect(path.contains(CGPoint(x: tab.midX, y: top ? 80 : 652)))
        #expect(!path.contains(CGPoint(x: 2, y: panel.midY)))
    }

    @Test("A shut page is wholly out of sight behind its tab's bar, and an open one is in its place",
          arguments: [CGSize(width: 388, height: 775), CGSize(width: 1362, height: 985), CGSize(width: 730, height: 1086)])
    func drawerHidesTheWholePage(_ size: CGSize) {
        let layout = ShellLayout.make(size: size, inFight: false, showsTrain: true)
        let wall = CGRect(x: layout.rail?.maxX ?? layout.well.minX, y: layout.well.minY,
                          width: layout.well.maxX - (layout.rail?.maxX ?? layout.well.minX), height: layout.well.height)
        for destination in [ShellDestination.skills, .home] {
            let drawer = PhoneShellDrawer(layout: layout, edge: layout.sourceEdge(for: destination))
            func page(at reveal: CGFloat) -> CGRect {
                let offset = drawer.offset(at: reveal)
                return layout.panel.offsetBy(dx: offset.width, dy: offset.height)
            }
            #expect(page(at: 1) == layout.panel)
            #expect(wall.intersection(page(at: 0)).isEmpty, "\(destination) shows \(wall.intersection(page(at: 0)))")
            #expect(!wall.intersection(page(at: 0.5)).isEmpty)
        }
    }

    @Test("A press part-way through a crossing starts its own from nothing, and never shows its page and hides it again")
    func crossingsOverlap() {
        #expect(PhoneShellCrossing().progress(at: 0) == 1)
        let first = PhoneShellCrossing(count: 1)
        #expect(first.progress(at: 0) == 0)
        #expect(first.progress(at: 0.25) == 0.25)
        #expect(first.progress(at: 1) == 1)
        // The second is pressed with the first a quarter of the way.
        let steps = stride(from: 0.25, through: 2, by: 0.25).map { PhoneShellCrossing(count: 2).progress(at: $0) }
        #expect(steps.first == 0 && steps.last == 1)
        #expect(steps == steps.sorted())
    }

    @Test("On iPad the outline leaves its tab sideways, and stays inside that tab's own tile",
          arguments: [CGSize(width: 1362, height: 985), CGSize(width: 1196, height: 787), CGSize(width: 730, height: 1086)],
          [false, true])
    func railOutline(_ size: CGSize, showsTrain: Bool) throws {
        let layout = ShellLayout.make(size: size, inFight: false, showsTrain: showsTrain)
        let rail = try #require(layout.rail)
        var top: CGFloat = 0
        for item in ShellDestination.railGroups(inFight: false, showsTrain: showsTrain).joined() {
            let height = item == .train ? ShellLayout.railTrainHeight : layout.railTabHeight
            let tab = CGRect(x: 0, y: top, width: rail.width, height: height)
            top += height
            let path = PhoneConnectedPanelShape(source: tab, panel: layout.panel, edge: .leading)
                .path(in: CGRect(origin: .zero, size: size))
            #expect(path.contains(CGPoint(x: tab.midX, y: tab.midY)))
            #expect(path.contains(CGPoint(x: layout.panel.midX, y: layout.panel.midY)))
            let gap = (rail.maxX + layout.panel.minX) / 2
            #expect(path.contains(CGPoint(x: gap, y: tab.midY)))
            #expect(!path.contains(CGPoint(x: gap, y: tab.minY + 2)))
            #expect(!path.contains(CGPoint(x: gap, y: tab.maxY - 2)))
        }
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

/// The real shell capsule, with deterministic readings rather than a server fixture.
@MainActor
final class PhoneResourceCapsuleRenderTests: XCTestCase {
    func testFourPopulatedReadingsUseTheRealHouseFontAtBothPhoneWidths() throws {
        try ReleaseCheck.leavesOut("draws the bar of levels at two widths")
        for width: CGFloat in [323, 350] {
            let capsule = PhoneResourceCapsule(
                chrome: ShellChrome(destination: .home, inFight: false, isConnected: true),
                hitPoints: 1_234, powerLevel: 49, energyBalance: -123, kinetics: 2_547_123,
                energyColour: RecoveryEnergyBalanceDisplay.colour(-123, otherwise: IronroadStyle.figure),
                showFitnessGuide: {}, openHome: {}, openInventory: {}, openConnection: {})
                .frame(width: width, height: 44)
            let renderer = ImageRenderer(content: capsule)
            renderer.scale = 3
            let image = try XCTUnwrap(renderer.uiImage)
            XCTAssertEqual(image.size, CGSize(width: width, height: 44))
            let attachment = XCTAttachment(image: image)
            attachment.name = "PC5-populated-capsule-\(Int(width))"
            attachment.lifetime = .keepAlways
            add(attachment)
            let pixels = try XCTUnwrap(image.cgImage)
            let cellWidth = (width - 16) / 4
            for (index, digits) in ["1234", "49", "123", "2547123"].enumerated() {
                let cell = CGRect(x: (8 + CGFloat(index) * cellWidth) * 3, y: 0,
                                  width: cellWidth * 3, height: 44 * 3)
                let reading = try XCTUnwrap(pixels.cropping(to: cell))
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = false
                try VNImageRequestHandler(cgImage: reading).perform([request])
                let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined()
                XCTAssertEqual(text.filter(\.isNumber), digits,
                               "Fact \(index) must render all its digits at \(width) points: \(text)")
            }
        }
    }
}
