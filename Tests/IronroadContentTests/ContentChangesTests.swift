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
}
