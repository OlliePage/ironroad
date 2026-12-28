import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("The loaded bar")
struct LoadedBarLayoutTests {
    private func drawn(_ kilograms: Double) -> [(String, CGFloat)] {
        LoadedBarLayout(eachSide: PlateRule.load(kilograms).eachSide).pieces.map { ($0.asset.replacingOccurrences(of: "LoadedBar", with: ""), $0.frame.minX) }
    }

    @Test("The heaviest plate is innermost, each stands a pixel from the next, and the clip closes them", arguments: [
        (82.5, ["Plate20", "Plate10", "Plate125", "Clip"], [67, 79, 89, 94]), (20, ["Clip"], [67]),
        (77.5, ["Plate20", "Plate5", "Plate25", "Plate125", "Clip"], [67, 79, 87, 93, 98]),
    ] as [(Double, [String], [CGFloat])])
    func plates(kilograms: Double, assets: [String], edges: [CGFloat]) {
        #expect(drawn(kilograms).map(\.0) == assets && drawn(kilograms).map(\.1) == edges)
    }

    @Test("However heavy, the clip is on the bar and every piece is centred on it", arguments: [260.0, 300, 357.5, 1_000])
    func heavy(kilograms: Double) throws {
        let pieces = LoadedBarLayout(eachSide: PlateRule.load(kilograms).eachSide).pieces, last = try #require(pieces.last)
        #expect(last.asset == "LoadedBarClip" && last.frame.maxX <= LoadedBarLayout.bar.frame.maxX)
        #expect(pieces.count == 7 && pieces.allSatisfy { $0.frame.midY == LoadedBarLayout.bar.frame.midY })
    }

    @Test("The words give the whole load, and say when these plates cannot make it", arguments: [
        (82.5, "20 + 10 + 1.25 each side"), (20, "Just the bar"), (15, "Lighter than the bar"),
        (80.5, "0.5 kg more than these plates make"), (300, "20 + 20 + 20 + 20 + 20 + 20 + 20 each side"),
    ] as [(Double, String)])
    func words(kilograms: Double, expected: String) { #expect(WorkoutLogCopy.onTheBar(PlateRule.load(kilograms)) == expected) }

    @Test("It is drawn as large as there is room for, in whole pixels of the screen")
    func scale() {
        let onPad = [500, 139, 105, 104, 70, 69].map { LoadedBarLayout.scale(in: $0, displayScale: 2) }
        #expect(onPad == [2, 1.5, 1.5, 1, 1, nil])
    }

    @Test("On iPad the card goes under the set where the bar is larger there, clear of the rest clock", arguments: [
        // The first set lying down and upright, one in the middle, and a late one with room over it.
        (153, 344, 609, false, 1.5, true), (128, 317, 985, false, 2, true), (209, 398, 609, false, 1, false), (320, 509, 609, false, 2, false),
        // Room neither over nor under, and the number keys up.
        (153, 540, 609, false, nil, false), (128, 317, 985, true, nil, false), (209, 317, 985, true, 1, false),
    ] as [(CGFloat, CGFloat, CGFloat, Bool, CGFloat?, Bool)])
    func card(button: CGFloat, openSet: CGFloat, foot: CGFloat, isTyping: Bool, scale: CGFloat?, isUnder: Bool) {
        let place = WeightCardPlace(button: button, openSet: openSet, foot: foot, card: 108, isTyping: isTyping, displayScale: 2)
        #expect(place.barScale == scale)
        #expect(place.isUnder == isUnder)
        if isUnder, let scale { #expect(openSet + WeightCardPlace.gap + 108 + LoadedBarLayout.size.height * scale < foot) }
    }
}
