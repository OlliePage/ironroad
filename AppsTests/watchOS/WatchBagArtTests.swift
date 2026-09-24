import IronroadCore
import Testing
@testable import Ironroad

/// Pins the Watch inventory's art for a bag slot with no owned-item record
/// (Ollie, 24 Sep: "on the Watch the clue scroll shows as a plain box; it
/// should show its picture as on the iPhone"). PR #149 (`it-quests-ui`) put
/// the clue scroll in the bag by id, `ClueScrollBag.idPrefix`-prefixed, with
/// no owned `EquipmentStatePayload` item behind it, so `WatchInventoryCell`
/// fell through to the generic "reserved / available on iPhone" box.
@Suite("Watch bag art for a slot with no owned-item record")
struct WatchBagArtTests {
    @Test("A clue scroll bag id draws the Quests glyph, the same art the phone reuses for it")
    func clueScrollIDMapsToQuestsArt() {
        let id = ClueScrollBag.idPrefix + "abc123"
        #expect(WatchBagArt.entry(forUnownedBagID: id) == WatchBagArt.Entry(assetName: "NavQuests", label: "Clue scroll"))
    }

    @Test("A clue casket's id maps the same way as its scroll: both share the one id prefix")
    func clueCasketIDMapsToQuestsArtToo() {
        // A casket keeps the scroll's own id (`ClueScrollBag.Entry.id`), so a
        // completed clue never needs a second mapping entry of its own.
        let id = ClueScrollBag.idPrefix + "finished-scroll"
        #expect(ClueScrollBag.isClueID(id))
        #expect(WatchBagArt.entry(forUnownedBagID: id) != nil)
    }

    @Test("An ordinary owned-item id has no unowned-bag art of its own: it draws through the owned item's asset instead")
    func ownedItemIDHasNoUnownedArt() {
        let id = "\(EquipmentItemID.ironboundBarbell.rawValue)@some-workout"
        #expect(!ClueScrollBag.isClueID(id))
        #expect(WatchBagArt.entry(forUnownedBagID: id) == nil)
    }

    @Test("The currency slot's id has no unowned-bag art: it draws through the Kinetics balance view instead")
    func currencyIDHasNoUnownedArt() {
        #expect(WatchBagArt.entry(forUnownedBagID: InventoryArrangement.currencyID) == nil)
    }

    @Test("No real item in the catalog can ever be mistaken for the clue scroll's id prefix, so the next catalog item cannot regress into this fallback")
    func noRealItemCollidesWithTheClueIDPrefix() {
        for definition in ItemCatalog.all {
            #expect(!ClueScrollBag.isClueID(definition.assetName))
            #expect(!ClueScrollBag.isClueID(definition.id.rawValue))
        }
    }
}
