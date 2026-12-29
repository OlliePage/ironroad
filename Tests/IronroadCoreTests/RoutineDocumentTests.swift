import Foundation
import Testing

@testable import IronroadCore

struct RoutineDocumentTests {
    private static let at = Date(timeIntervalSince1970: 1_798_000_000)

    private static func exercise(_ sets: [LoggedSet] = [LoggedSet(kind: "normal", weightKilograms: 80, repetitions: 8)], rest: Int = 120)
        -> RoutineDocument.Exercise {
        .init(templateID: "press", title: "Press", notes: "Slowly", restSeconds: rest, supersetID: 1, sets: sets.map { .init(set: $0) })
    }

    private static func document(id: String = RoutineDocument.newID(), title: String = "Push A", _ exercises: [RoutineDocument.Exercise] = [exercise()])
        -> RoutineDocument {
        RoutineDocument(id: id, title: title, createdAt: at, exercises: exercises)
    }

    @Test("The first change of one of Hevy's makes the player's own, and so does the first of a ready-made one; each remembers it")
    func ownVersion() throws {
        let hevy = Self.document(id: "b459cba5")
        let own = hevy.ownVersion(at: Self.at)
        #expect(own.isOwn && own.sourceRoutineID == "b459cba5" && own.titleIsTyped && own.revision == 0)
        #expect(own.exercises == hevy.exercises && own.title == "Push A")
        let starter = try #require(StarterRoutines.all.first).document(at: Self.at)
        #expect(!starter.isOwn && starter.ownVersion(at: Self.at).sourceRoutineID == starter.id)
        #expect(own.isFromHevy && !starter.ownVersion(at: Self.at).isFromHevy)
        #expect(try own.validated() == own)
    }

    @Test("A name is trimmed, and one with nothing in it is still a routine")
    func kept() throws {
        #expect(try Self.document(title: "  Push A\n", []).validated().title == "Push A")
        #expect(try Self.document(title: String(repeating: "a", count: 60)).validated().title.count == 60)
        // Not filled in yet, as a run in a routine is.
        #expect(throws: Never.self) { try Self.document([Self.exercise([LoggedSet(kind: "normal")])]).validated() }
    }

    @Test("Whatever a workout could not be sent with is refused, by name")
    func refused() throws {
        let set = LoggedSet(kind: "normal", repetitions: 8)
        func many(_ exercises: Int, _ sets: Int) -> [RoutineDocument.Exercise] {
            (0..<exercises).map { _ in Self.exercise(Array(repeating: set, count: sets)) }
        }
        var later = Self.document()
        later.schemaVersion = 2
        let twice = Self.exercise()
        let cases: [(RoutineDocument, String)] = [
            (later, "schemaVersion"),
            (Self.document(id: "b459cba5"), "id"), (Self.document(id: "starter-push"), "id"),
            (Self.document(id: "ir-" + UUID().uuidString), "id"),
            (Self.document(title: String(repeating: "a", count: 61)), "title"), (Self.document(title: "  "), "title"),
            (Self.document(title: "Push\u{0}"), "title"),
            (Self.document(many(41, 1)), "exercises"), (Self.document([twice, twice]), "exercises"),
            (Self.document(many(1, 31)), "sets"), (Self.document(many(17, 30)), "sets"),
            (Self.document([Self.exercise(rest: 610)]), "restSeconds"), (Self.document([Self.exercise(rest: -15)]), "restSeconds"),
            (Self.document([Self.exercise([LoggedSet(kind: "normal", weightKilograms: -1)])]), "weightKilograms"),
            (Self.document([Self.exercise([LoggedSet(kind: "normal", weightKilograms: 1_001)])]), "weightKilograms"),
            (Self.document([Self.exercise([LoggedSet(kind: "normal", repetitions: 1_001)])]), "repetitions"),
            (Self.document([Self.exercise([LoggedSet(kind: "heavy")])]), "kind"),
        ]
        for (document, field) in cases {
            #expect(throws: RoutineDocumentError.invalid(field)) { try document.validated() }
        }
        #expect(throws: Never.self) { try Self.document(many(16, 30)).validated() }
    }
}
