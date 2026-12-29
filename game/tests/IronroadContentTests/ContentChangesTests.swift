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

    @Test("A changed rest fact says it waits for an app release, and a diary edit does not")
    func changedRestFact() {
        func document(_ text: String, motto: String = "On.") -> ContentDocument {
            ContentDocument(diaries: [DiaryRow(id: "road", position: 1, name: "Road", motto: motto, icon: "road")],
                            restFacts: [RestFactRow(id: "f", position: 1, text: text, citationID: "c", evidence: "E.")])
        }
        let note = "Rest facts changed. They reach players with the next app release; live diary publishing does not carry them."
        #expect(ContentChanges.report(old: document("One."), new: document("Two."), library: Self.library).contains(note))
        #expect(!ContentChanges.report(old: document("One."), new: document("One.", motto: "Up."), library: Self.library).contains(note))
    }

    // MARK: - Items players may own

    private static func row(_ id: String, logGroup: String? = "workouts") -> ItemRow {
        ItemRow(id: id, position: 10, name: "Test Sword", kind: "weapon", sellPrice: 5, assetName: "test_sword", logGroup: logGroup)
    }

    private static func lost(from old: [ItemRow], to new: [ItemRow], neverShipped: Set<String> = []) -> [String] {
        ContentChanges.lostItemProblems(old: ContentDocument(items: old), new: ContentDocument(items: new),
                                        neverShipped: neverShipped).map(\.description)
    }

    private static func gone(_ id: String) -> String {
        "item \(id): the row was there at the last check and is gone, but players may own one; put it back "
            + "(docs/operations/content.md says how to rename or retire an item), "
            + "or add --never-shipped \(id) if no release has ever had it"
    }

    @Test("A row that was deleted, or given another id, is refused by the id it had")
    func lostItemRow() {
        #expect(Self.lost(from: [Self.row("test_sword"), Self.row("test_axe")], to: [Self.row("test_axe")]) == [Self.gone("test_sword")])
        #expect(Self.lost(from: [Self.row("test_sword")], to: [Self.row("test_sabre")]) == [Self.gone("test_sword")])
        // The file can hold one id twice by now, once with a stray space.
        #expect(Self.lost(from: [Self.row("test_sword")], to: [Self.row("test_axe"), Self.row("test_axe")]) == [Self.gone("test_sword")])
    }

    @Test("An item that leaves the item log is refused, and one that moves within it or was never in it is not")
    func lostLogPlace() {
        let blanked = "item test_sword: log_group was workouts at the last check and is blank now, but players may have found one; "
            + "put it back, or add --never-shipped test_sword if no release has ever had it"
        #expect(Self.lost(from: [Self.row("test_sword")], to: [Self.row("test_sword", logGroup: nil)]) == [blanked])
        #expect(Self.lost(from: [Self.row("test_sword")], to: [Self.row("test_sword", logGroup: "monsters")]) == [])
        #expect(Self.lost(from: [Self.row("coins", logGroup: nil)], to: [Self.row("coins", logGroup: nil)]) == [])
        #expect(Self.lost(from: [], to: [Self.row("test_sword")]) == [])
    }

    @Test("An item said never to have shipped may go or leave the log, and no other may")
    func neverShippedItem() {
        let old = [Self.row("test_sword"), Self.row("test_axe"), Self.row("test_bow")]
        let new = [Self.row("test_axe", logGroup: nil)]
        #expect(Self.lost(from: old, to: new, neverShipped: ["test_sword", "test_axe"]) == [Self.gone("test_bow")])
        #expect(Self.lost(from: old, to: new, neverShipped: ["test_sword", "test_axe", "test_bow"]) == [])
    }
}
