import Foundation
import Testing

@testable import IronroadCore

struct OwnExerciseTests {
    private static let id = "own-3f2504e0-4f89-41d3-9a0c-0305e82c33aa"

    private static func made(id: String = id, _ name: String = "Zercher squat", _ main: Skill = .quads, _ others: [Skill] = [.back]) -> OwnExercise {
        OwnExercise(id: id, name: name, main: main, others: others, counted: .weightAndRepetitions)
    }

    @Test("A name is trimmed, and a new ID is a whole one")
    func valid() throws {
        #expect(try Self.made("  Zercher squat\n").validated().name == "Zercher squat")
        #expect(try Self.made(String(repeating: "é", count: 60), .chest, [.back, .core, .calves, .biceps, .glutes]).validated().others.count == 5)
        #expect(OwnExerciseID.isWhole(OwnExerciseID.new()) && OwnExerciseID.isOwn(Self.id) && !OwnExerciseID.isOwn("79D0BB3A"))
    }

    @Test("What no exercise may be is refused by the field's name", arguments: [
        (made("  "), "name"), (made(String(repeating: "a", count: 61)), "name"), (made("a\0b"), "name"), (made("A", .endurance, []), "main"),
        (made("A", .chest, [.back, .core, .calves, .biceps, .glutes, .quads]), "others"), (made("A", .chest, [.back, .chest]), "others"),
        (made("A", .chest, [.back, .back]), "others"), (made("A", .chest, [.prayer]), "others"), (made(id: "79D0BB3A"), "id"),
        (made(id: "own-1"), "id"), (made(id: id.uppercased()), "id"),
    ] as [(OwnExercise, String)])
    func refused(exercise: OwnExercise, field: String) {
        #expect(throws: OwnExerciseError.invalid(field)) { try exercise.validated() }
    }

    @Test("In the list it says who made it, what it works in the player's order, and can be read back to be corrected")
    func listed() throws {
        let exercise = Self.made("Bench Press (Barbell)", .core, [.back, .biceps]), at = Date(timeIntervalSince1970: 1_798_000_000)
        let listing = TrainExerciseListing(exercise, madeAt: at)
        #expect(listing.shortName == nil && listing.mark == nil && listing.movement == nil)
        #expect(listing.mainSkills == [.core] && listing.otherSkills == [.back, .biceps] && listing.entryKind == .weighted)
        #expect(listing.own == exercise)
        for counted in OwnExercise.Counted.allCases {
            #expect(TrainExerciseListing(OwnExercise(name: "A", main: .core, counted: counted), madeAt: at).own?.counted == counted)
        }
        #expect(TrainExerciseListing(id: "bench", title: "Bench", entryKind: .weighted, mainSkills: [.chest]).own == nil)
    }
}
