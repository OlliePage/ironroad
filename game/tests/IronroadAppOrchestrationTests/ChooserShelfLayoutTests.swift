import Foundation
import IronroadAppOrchestration
import Testing

@Suite("The folders over the list while a routine is held")
struct ChooserShelfLayoutTests {
    @Test("Each folder is under its own part of the list, with a gap between")
    func few() {
        let layout = ChooserShelfLayout(folderIDs: [7, -1], isLoose: true, height: 222)
        #expect(layout.shelves == [.folder(7), .folder(-1), .new] && layout.rowHeight == 60)
        #expect(layout.shelf(at: 10) == .folder(7) && layout.shelf(at: 64) == nil && layout.shelf(at: 70) == .folder(-1) && layout.shelf(at: 190) == .new)
        #expect(layout.shelf(at: -5) == nil && layout.shelf(at: 215) == nil && layout.shelf(at: 300) == nil)
    }

    @Test("One in a folder can be taken out of it")
    func out() {
        let layout = ChooserShelfLayout(folderIDs: [7], isLoose: false, height: 222)
        #expect(layout.shelves == [.folder(7), .none, .new])
    }

    @Test("Every folder of a long list comes under the finger without leaving the list")
    func many() {
        let ids = Array(1...20), layout = ChooserShelfLayout(folderIDs: ids, isLoose: false, height: 222)
        #expect(layout.rowHeight == ChooserShelfLayout.lowest)
        let reached = Set(stride(from: CGFloat(1), through: 221, by: 0.5).compactMap(layout.shelf))
        #expect(reached == Set(layout.shelves))
    }
}
