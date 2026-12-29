import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Testing
@testable import IronroadAppOrchestration

@Suite("Diary celebration: its place in the window")
struct DiaryCelebrationLayoutTests {
    private static let landscape = [CGSize(width: 1_376, height: 1_032), CGSize(width: 1_210, height: 834),
                                    CGSize(width: 1_133, height: 744)]
    private static let upright = [CGSize(width: 1_032, height: 1_376), CGSize(width: 834, height: 1_210),
                                  CGSize(width: 744, height: 1_133)]
    private static let phones = [375, 393, 402, 430, 440].map { CGSize(width: $0, height: 852) }

    private func layout(_ size: CGSize) -> DiaryCelebrationLayout { DiaryCelebrationLayout(size: size, safeTop: 24) }

    @Test("Every iPhone keeps the iPhone's arrangement and the iPhone's fireworks", arguments: phones)
    func phone(_ size: CGSize) {
        #expect(!layout(size).isPad)
        #expect(layout(size).spread == 1)
        #expect(layout(size).taskSpread == 1)
        #expect(!layout(size).standsInHalves)
    }

    @Test("It changes where the shell underneath changes, and does not flicker there")
    func edge() {
        #expect(DiaryCelebrationLayout(size: CGSize(width: 699, height: 1_000), safeTop: 0).style == .phone)
        #expect(DiaryCelebrationLayout(size: CGSize(width: 700, height: 1_000), safeTop: 0).style == .pad)
        #expect(DiaryCelebrationLayout(size: CGSize(width: 690, height: 1_000), safeTop: 0, previous: .pad).style == .pad)
        #expect(DiaryCelebrationLayout(size: CGSize(width: 689, height: 1_000), safeTop: 0, previous: .pad).style == .phone)
    }

    @Test("On its side an iPad has two halves, side by side and inside the window", arguments: landscape)
    func halves(_ size: CGSize) {
        let layout = layout(size)
        #expect(layout.standsInHalves)
        #expect(layout.column == 480)
        #expect(layout.column * 2 + layout.halfGap <= size.width - 80)
    }

    @Test("Upright it has one column", arguments: upright)
    func column(_ size: CGSize) {
        #expect(!layout(size).standsInHalves)
        #expect(layout(size).column == 520)
    }

    @Test("The crest is drawn in whole pixels, and at the drawn sizes")
    func crest() {
        #expect(Self.landscape.map { layout($0).crestSize } == [252, 216, 180])
        #expect(Self.upright.map { layout($0).crestSize } == [216, 180, 180])
    }

    @Test("Sparks fly at least as far, for their crest, as an iPhone's", arguments: landscape + upright)
    func spread(_ size: CGSize) {
        let layout = layout(size)
        #expect(layout.spread >= Double(layout.crestSize / 144))
        #expect(layout.spread <= 1.9)
    }

    /// Kicker, bar and headline round the crest; words, chest and two buttons.
    @Test("The longest page fits without scrolling", arguments: landscape + upright)
    func fits(_ size: CGSize) {
        let layout = layout(size)
        let crestSide = layout.crestSize + 22 + 41 + 58 + 60
        let wordsSide = 112 + 44 + layout.chestSize + 30 + 108 + 72
        let needed = layout.standsInHalves ? max(crestSide, wordsSide) : crestSide + wordsSide + 20
        #expect(needed + 80 <= size.height, "\(size): \(needed)")
    }

    @Test("The reward chest is one and a half times the iPhone's where the height allows")
    func chest() {
        let stages = (Self.landscape + Self.upright).map { layout($0).chestStageHeight(rewards: 1, full: 402) / 402 }
        #expect(stages[0] == 1.5)
        #expect(stages[1] > 1.15 && stages[1] < 1.3)
        #expect(stages[2] > 0.9, "a mini on its side is about an iPhone's height")
        #expect(stages[3...].allSatisfy { $0 == 1.5 })
    }

    @Test("The chest's page stays inside its window, and the cross inside the page", arguments: landscape + upright)
    func chestPage(_ size: CGSize) {
        let layout = layout(size)
        #expect(CGRect(origin: .zero, size: size).contains(layout.chestPanel))
        let cross = CGRect(x: size.width - 64, y: layout.crossTop, width: 44, height: 44)
        #expect(layout.chestPanel.contains(cross))
    }
}
