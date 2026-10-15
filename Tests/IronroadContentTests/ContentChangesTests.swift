import Foundation
import Testing
import IronroadCore

@testable import IronroadContent

/// `ContentChanges.report`, with hand-made documents and a hand-made
/// library — never the real content file or fixture, so these prove the
/// diff logic itself, not today's particular movements.
@Suite("Content changes")
struct ContentChangesTests {
    private static let library = [
        HevyLibraryTemplate(title: "Pull Up", type: "reps_only", primaryMuscleGroup: "lats", isCustom: false),
        HevyLibraryTemplate(title: "Kipping Pull Up", type: "reps_only", primaryMuscleGroup: "lats", isCustom: false)
    ]

    private static func document(_ movements: [MovementRow]) -> ContentDocument {
        ContentDocument(movements: movements)
    }

    @Test("Identical documents print only the no-changes line")
    func identicalDocuments() {
        let doc = ContentDocument()
        #expect(ContentChanges.report(old: doc, new: doc, library: Self.library) == [
            "No changes since the last check."
        ])
    }

    @Test("A none_of edit that newly accepts a title prints the task line plus \"now also accepts\"")
    func newlyAcceptedTitle() {
        let old = Self.document([MovementRow(id: "pull-up", types: "reps_only", anyOf: "pull up", noneOf: "kipping")])
        let new = Self.document([MovementRow(id: "pull-up", types: "reps_only", anyOf: "pull up")])
        #expect(ContentChanges.report(old: old, new: new, library: Self.library) == [
            "Since the last check: 0 tasks added, 0 changed, 0 removed.",
            "movement pull-up now also accepts: Kipping Pull Up"
        ])
    }

    @Test("An edit that drops an accepted title prints the task line plus \"no longer accepts\"")
    func droppedAcceptedTitle() {
        let old = Self.document([MovementRow(id: "pull-up", types: "reps_only", anyOf: "pull up")])
        let new = Self.document([MovementRow(id: "pull-up", types: "reps_only", anyOf: "pull up", noneOf: "kipping")])
        #expect(ContentChanges.report(old: old, new: new, library: Self.library) == [
            "Since the last check: 0 tasks added, 0 changed, 0 removed.",
            "movement pull-up no longer accepts: Kipping Pull Up"
        ])
    }

    @Test("A movement absent from the old document prints the task line plus \"is new and accepts\"")
    func newMovement() {
        let old = Self.document([])
        let new = Self.document([MovementRow(id: "pull-up", types: "reps_only", anyOf: "pull up")])
        #expect(ContentChanges.report(old: old, new: new, library: Self.library) == [
            "Since the last check: 0 tasks added, 0 changed, 0 removed.",
            "movement pull-up is new and accepts 2 titles"
        ])
    }

    private static let itemNote =
        "Item changes reach players with the next app release and server deploy; publish sends diaries only."

    private static func sword(power: Int = 10) -> (ItemRow, [ItemMoveRow]) {
        (ItemRow(id: "test_sword", position: 10, name: "Test Sword", kind: "weapon", slot: "weapon", sellPrice: 5,
                 assetName: "test_sword"),
         [ItemMoveRow(itemID: "test_sword", position: 1, name: "Jab", power: power, damageType: "slash", staminaCost: 1),
          ItemMoveRow(itemID: "test_sword", position: 2, name: "Cleave", power: 20, damageType: "slash", staminaCost: 2)])
    }

    private static func swordDocument(power: Int = 10, oneIn: Double? = nil) -> ContentDocument {
        let (item, moves) = sword(power: power)
        return ContentDocument(items: [item], itemMoves: moves,
                               gearDrops: oneIn.map { [GearDropRow(itemID: "test_sword", oneIn: $0)] } ?? [])
    }

    @Test("An added item is listed by id, with the release reminder")
    func addedItem() {
        #expect(ContentChanges.report(old: ContentDocument(), new: Self.swordDocument(), library: Self.library) == [
            "Since the last check: 0 tasks added, 0 changed, 0 removed.",
            "Items since the last check: 1 added (test_sword), 0 changed, 0 removed.",
            Self.itemNote
        ])
    }

    @Test("Editing only a weapon's move power counts the item as changed")
    func changedMovePower() {
        #expect(ContentChanges.report(old: Self.swordDocument(), new: Self.swordDocument(power: 11),
                                      library: Self.library) == [
            "Since the last check: 0 tasks added, 0 changed, 0 removed.",
            "Items since the last check: 0 added, 1 changed (test_sword), 0 removed.",
            Self.itemNote
        ])
    }

    @Test("A removed item is listed by id")
    func removedItem() {
        #expect(ContentChanges.report(old: Self.swordDocument(), new: ContentDocument(), library: Self.library) == [
            "Since the last check: 0 tasks added, 0 changed, 0 removed.",
            "Items since the last check: 0 added, 0 changed, 1 removed (test_sword).",
            Self.itemNote
        ])
    }

    @Test("Changing only a gear-drop's odds counts the item as changed")
    func changedGearDropOdds() {
        #expect(ContentChanges.report(old: Self.swordDocument(oneIn: 150), new: Self.swordDocument(oneIn: 100),
                                      library: Self.library) == [
            "Since the last check: 0 tasks added, 0 changed, 0 removed.",
            "Items since the last check: 0 added, 1 changed (test_sword), 0 removed.",
            Self.itemNote
        ])
    }
}
