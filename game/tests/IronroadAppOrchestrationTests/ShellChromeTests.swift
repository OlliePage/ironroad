import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import IronroadAppOrchestration
import Testing

@Suite("Shell chrome")
struct ShellChromeTests {
    @Test("Every connected destination has the same four resource facts", arguments: ShellDestination.allCases)
    func everyDestination(_ destination: ShellDestination) {
        #expect(ShellChrome(destination: destination, inFight: false, isConnected: true).capsule
            == .facts([.hitpoints, .powerLevel, .energy, .kinetics]))
    }

    @Test("Unconnected destinations never invent resource readings", arguments: ShellDestination.allCases)
    func unconnected(_ destination: ShellDestination) {
        #expect(ShellChrome(destination: destination, inFight: false, isConnected: false).capsule == .notConnected)
    }

    @Test("Uncovered world keeps the facts and active combat keeps its own resources")
    func worldAndFight() {
        #expect(ShellChrome(destination: nil, inFight: false, isConnected: true).capsule
            == .facts([.hitpoints, .powerLevel, .energy, .kinetics]))
        #expect(ShellChrome(destination: .bag, inFight: true, isConnected: true).capsule == .hidden)
    }

    @Test("Resource readings group thousands and reserve dashes for unanswered connected facts")
    func readings() {
        #expect(ShellChrome.reading(.hitpoints, hitPoints: 1_234, powerLevel: 49, energyBalance: 0, kinetics: 2_547) == "1,234")
        #expect(ShellChrome.reading(.powerLevel, hitPoints: nil, powerLevel: 49, energyBalance: nil, kinetics: nil) == "49")
        #expect(ShellChrome.reading(.energy, hitPoints: nil, powerLevel: 49, energyBalance: -123, kinetics: nil) == "-123")
        #expect(ShellChrome.reading(.kinetics, hitPoints: nil, powerLevel: 49, energyBalance: nil, kinetics: 2_547) == "2,547")
        #expect(ShellChrome.reading(.hitpoints, hitPoints: nil, powerLevel: 49, energyBalance: nil, kinetics: nil) == "—")
    }
}

@Suite("Floating resource placement")
struct FloatingResourcePlacementTests {
    private let well = CGRect(x: 4, y: 79, width: 353, height: 486)
    private let pill = CGSize(width: 310, height: 44)

    @Test("Default is centred immediately above the bottom rail")
    func defaultPosition() {
        #expect(FloatingResourcePosition().frame(in: well, size: pill)
            == CGRect(x: 25.5, y: 521, width: 310, height: 44))
    }

    @Test("Every drag corner is clamped and round trips as fractions", arguments: [
        CGPoint(x: -10_000, y: -10_000), CGPoint(x: 10_000, y: -10_000),
        CGPoint(x: -10_000, y: 10_000), CGPoint(x: 10_000, y: 10_000)
    ])
    func corner(_ point: CGPoint) {
        let position = FloatingResourcePosition(center: point, in: well, size: pill)
        let frame = position.frame(in: well, size: pill)
        #expect(well.contains(frame))
        let restored = FloatingResourcePosition(horizontal: position.horizontal, vertical: position.vertical)
        #expect(restored.frame(in: well, size: pill) == frame)
        let small = CGRect(x: 4, y: 79, width: 298, height: 320)
        #expect(small.contains(restored.frame(in: small, size: CGSize(width: 280, height: 44))))
    }

    @Test("Invalid saved positions recover and oversized pills stay inside the well")
    func invalidAndTinyFrames() {
        let position = FloatingResourcePosition(horizontal: .nan, vertical: .infinity)
        #expect(position.frame(in: well, size: pill) == CGRect(x: 25.5, y: 521, width: 310, height: 44))
        let tiny = CGRect(x: 4, y: 79, width: 120, height: 20)
        #expect(tiny.contains(position.frame(in: tiny, size: pill)))
    }

    @Test("A guide follows a moved pill and stays between the rails")
    func guidePosition() {
        let topPill = CGRect(x: 25, y: 79, width: 310, height: 44)
        let bottomPill = CGRect(x: 25, y: 521, width: 310, height: 44)
        let guide = CGSize(width: 264, height: 240)
        let upper = FloatingResourcePosition.guideFrame(anchor: topPill, size: guide, in: well)
        let lower = FloatingResourcePosition.guideFrame(anchor: bottomPill, size: guide, in: well)
        #expect(upper.minY >= topPill.maxY)
        #expect(lower.maxY <= bottomPill.minY)
        #expect(well.contains(upper))
        #expect(well.contains(lower))
    }

    @Test("The measured card clears both rails, a shrunk workout and the parked pill",
          arguments: [320, 375, 402, 430, 768])
    func measuredGuide(width: Int) {
        let panel = CGRect(x: width == 768 ? 82 : 8, y: 82, width: CGFloat(width - (width == 768 ? 84 : 16)), height: 438)
        let bar = CGRect(x: panel.minX, y: panel.maxY - 58, width: panel.width, height: 58)
        let pill = CGRect(x: panel.minX, y: panel.minY, width: panel.width, height: 44)
        let area = FloatingResourcePosition.guidePanel(in: panel, liveBar: bar, pill: pill)
        for height in [156, 235, 287, 391] {
            let frame = FloatingResourcePosition.guideFrame(anchor: nil, size: CGSize(width: 264, height: CGFloat(height)), in: area)
            #expect(panel.contains(frame))
            #expect(!frame.intersects(bar) && !frame.intersects(pill))
            #expect(frame.height == min(CGFloat(height), area.height))
            #expect(frame.midY == area.midY && frame.midX == area.midX)
        }
    }
}
