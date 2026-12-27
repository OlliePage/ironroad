import Foundation
import IronroadCore
@testable import IronroadAppOrchestration
import Testing

@Suite("Diary shelf")
struct DiaryShelfTests {
    private func row(_ id: DiaryID, reward: Bool = false) -> DiaryListRow {
        DiaryListRow(id: id, name: id.rawValue, icon: "book", countText: "", fractionText: "",
                     markers: [], isComplete: false, rewardWaiting: reward)
    }

    private var rows: [DiaryListRow] { [row("barbell"), row("road", reward: true), row("water", reward: true)] }

    @Test("with nothing chosen an iPad opens the first diary with a reward, else the first")
    func openingDiary() {
        let shelf = DiaryShelf()
        #expect(shelf.shown(in: rows) == "road")
        #expect(shelf.shown(in: [row("barbell"), row("road")]) == "barbell")
        #expect(shelf.shown(in: []) == nil)
        #expect(shelf.chosen == nil)
    }

    @Test("claiming the reward it was opened for does not turn the page")
    func claimingKeepsThePage() {
        var shelf = DiaryShelf()
        shelf.settle(in: rows)
        let claimed = [row("barbell"), row("road"), row("water", reward: true)]
        #expect(shelf.shown(in: claimed) == "road")
        #expect(shelf.chosen == nil)
    }

    @Test("a diary the player opened stays chosen, and going back to the list leaves it as the one read last")
    func openAndClose() {
        var shelf = DiaryShelf()
        shelf.settle(in: rows)
        shelf.open("water")
        #expect(shelf.chosen == "water")
        shelf.settle(in: rows)
        #expect(shelf.shown(in: rows) == "water")
        shelf.close()
        #expect(shelf.chosen == nil)
        #expect(shelf.shown(in: rows) == "water")
        // A second tap on Achievements has nothing left to close.
        shelf.close()
        #expect(shelf.shown(in: rows) == "water")
    }

    @Test("a diary the server no longer sends is never shown")
    func missingDiary() {
        var shelf = DiaryShelf()
        shelf.open("prayer")
        #expect(shelf.shown(in: rows) == "road")
        shelf.settle(in: rows)
        #expect(shelf.standIn == "road")
    }

    @Test("the arrow keys stop at either end")
    func neighbours() {
        var shelf = DiaryShelf()
        shelf.open("barbell")
        #expect(shelf.neighbour(-1, in: rows) == nil)
        #expect(shelf.neighbour(1, in: rows) == "road")
        shelf.open("water")
        #expect(shelf.neighbour(1, in: rows) == nil)
        #expect(shelf.neighbour(1, in: []) == nil)
    }

    @Test("each iPad page gets its own arrangement", arguments: [
        // 13-inch, 11-inch and mini on their sides, then upright.
        (CGSize(width: 1_209, height: 880), false, 330.0, 2, false),
        (CGSize(width: 1_043, height: 683), false, 288.0, 2, true),
        (CGSize(width: 966, height: 592), false, 288.0, 2, true),
        (CGSize(width: 865, height: 1_170), false, 288.0, 1, false),
        (CGSize(width: 679, height: 1_004), false, 264.0, 1, false),
        (CGSize(width: 589, height: 927), true, 589.0, 1, false),
    ])
    func arrangement(size: CGSize, stacked: Bool, list: CGFloat, pages: Int, compact: Bool) {
        let layout = DiaryBookLayout.make(size: size, sideBySide: 640, gap: 14)
        #expect(layout == DiaryBookLayout(isStacked: stacked, listWidth: list, pages: pages, isCompact: compact))
    }

    @Test("tiles make room for what was finished last, or fill the column when they cannot")
    func tiles() {
        // Room for everything: 10 tiles, 9 gaps, and the rest.
        #expect(DiaryBookLayout.tileHeight(rows: 10, in: 880, above: 37, below: 220) == 56)
        // Too short for all of it: the ten fill the height by themselves.
        #expect(DiaryBookLayout.tileHeight(rows: 10, in: 683, above: 37, below: 220) == 58)
        // Never too small for the crest, never a slab.
        #expect(DiaryBookLayout.tileHeight(rows: 10, in: 300, above: 37, below: 220) == 48)
        #expect(DiaryBookLayout.tileHeight(rows: 2, in: 880, above: 37, below: 0) == 72)
        #expect(DiaryBookLayout.tileHeight(rows: 0, in: 880, above: 37, below: 0) == 48)
    }
}
