import Foundation
import Testing

@testable import IronroadCore

struct RoutineSavesTests {
    private static func at(_ seconds: Double) -> Date { Date(timeIntervalSince1970: 1_798_000_000 + seconds) }
    private static let id = RoutineDocument.newID()

    private static func document(_ title: String, revision: Int = 0) -> RoutineDocument {
        RoutineDocument(id: id, title: title, revision: revision, createdAt: at(0), exercises: [])
    }

    @Test("Many changes together go once, and a long run of them never waits past five seconds")
    func together() {
        var saves = RoutineSaves()
        for step in 0..<10 { saves.changed(Self.document("\(step)"), at: Self.at(Double(step) / 10)) }
        #expect(saves.sendAt() == Self.at(1.9))
        let sent = saves.sending()
        #expect(sent?.document.title == "9" && sent?.baseRevision == 0 && saves.sending() == nil && saves.sendAt() == nil)
        saves.answered(.saved(revision: 1), at: Self.at(2))
        #expect(!saves.hasUnsent && saves.document?.revision == 1)
        for step in 0..<12 { saves.changed(Self.document("\(step)"), at: Self.at(10 + Double(step) / 2)) }
        #expect(saves.sendAt() == Self.at(15))
    }

    @Test("A change made while one is on its way goes next, on the new revision, and the answer does not undo it")
    func whileSending() {
        var saves = RoutineSaves(saved: Self.document("A", revision: 3))
        saves.changed(Self.document("B", revision: 3), at: Self.at(0))
        #expect(saves.sending()?.baseRevision == 3)
        saves.changed(Self.document("C", revision: 3), at: Self.at(1))
        saves.answered(.saved(revision: 4), at: Self.at(2))
        #expect(saves.document?.title == "C")
        let next = saves.sending()
        #expect(next?.document.title == "C" && next?.baseRevision == 4)
    }

    @Test("One with no answer goes again as it was, before anything newer, and after a restart too")
    func noAnswerGoesFirst() throws {
        var saves = RoutineSaves(saved: Self.document("Old", revision: 3))
        saves.changed(Self.document("A"), at: Self.at(0))
        _ = saves.sending()
        saves.answered(.noAnswer, at: Self.at(10))
        saves.changed(Self.document("B"), at: Self.at(11))
        #expect(saves.sendAt() == Self.at(25) && saves.document?.title == "B")
        // Closed with the request still out: it goes at once.
        var reopened = try JSONDecoder().decode(RoutineSaves.self, from: JSONEncoder().encode(saves))
        #expect(try #require(reopened.sendAt()) < Self.at(0) && reopened.document?.title == "B")
        for index in 0...1 {
            var copy = index == 0 ? saves : reopened
            let again = copy.sending()
            #expect(again?.document.title == "A" && again?.baseRevision == 3)
            copy.answered(.saved(revision: 4), at: Self.at(26))
            let newer = copy.sending()
            #expect(newer?.document.title == "B" && newer?.baseRevision == 4)
        }
        _ = reopened.sending()
    }

    @Test("Another device's change wins, and one deleted there ends it")
    func elsewhere() {
        var saves = RoutineSaves(saved: Self.document("Old", revision: 3))
        saves.changed(Self.document("Mine"), at: Self.at(0))
        _ = saves.sending()
        saves.changed(Self.document("Mine still"), at: Self.at(1))
        saves.answered(.changedElsewhere(Self.document("Theirs", revision: 7)), at: Self.at(2))
        #expect(saves.document?.title == "Theirs" && !saves.hasUnsent && saves.sendAt() == nil)
        saves.changed(Self.document("Again"), at: Self.at(3))
        #expect(saves.sending()?.baseRevision == 7)
        saves.answered(.gone, at: Self.at(4))
        #expect(saves.isGone && saves.sendAt() == nil && !saves.hasUnsent)
        saves.changed(Self.document("Too late"), at: Self.at(5))
        #expect(saves.sending() == nil)
    }

    @Test("One refused goes back to the last saved copy, or is kept unsent until it is changed")
    func refused() {
        var saves = RoutineSaves(saved: Self.document("Old", revision: 3))
        saves.changed(Self.document("Bad"), at: Self.at(0))
        _ = saves.sending()
        saves.answered(.refused, at: Self.at(1))
        #expect(saves.document?.title == "Old" && saves.sendAt() == nil)
        var new = RoutineSaves()
        new.changed(Self.document("Bad"), at: Self.at(0))
        _ = new.sending()
        new.answered(.refused, at: Self.at(1))
        #expect(new.document?.title == "Bad" && new.sendAt() == nil && new.sending() == nil)
        new.changed(Self.document("Mended"), at: Self.at(2))
        #expect(new.sending()?.document.title == "Mended")
    }
}
