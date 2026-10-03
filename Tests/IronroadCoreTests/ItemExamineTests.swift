import Foundation
import Testing

@testable import IronroadCore

@Suite("Item examine text")
struct ItemExamineTests {
    @Test("Every fragment says which unlock it collects towards and how many it takes")
    func everyFragmentHasExamineText() {
        let fragments = ItemCatalog.all.filter { $0.kind == .fragment }
        #expect(!fragments.isEmpty)
        for item in fragments {
            let text = ItemExamine.text(for: item.id)
            #expect(text != ItemExamine.fallback, "\(item.id.rawValue) has no examine text")
            let set = FragmentSets.all.first { $0.itemID == item.id }
            #expect(set != nil, "\(item.id.rawValue) belongs to no fragment set")
            if let set {
                #expect(text.contains(set.name), "\(item.id.rawValue): \"\(text)\" does not name \(set.name)")
            }
        }
    }

    @Test("The unlock count comes from the rule itself")
    func unlockCountMatchesRule() {
        #expect(FragmentSets.fragmentsToUnlock == 5)
        #expect(
            ItemExamine.text(for: FragmentSets.ironFrame.itemID)
                == "A corner of a riveted tile frame. Collect five to unlock Iron Frame."
        )
    }
}
