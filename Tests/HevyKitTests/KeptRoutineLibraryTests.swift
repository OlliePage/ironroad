import Foundation
import IronroadCore
import Testing

@testable import HevyKit

/// What pressing the round arrow does to the routines Ironroad keeps.
struct KeptRoutineLibraryTests {
    private static let at = Date(timeIntervalSince1970: 1_798_000_000)
    private static let nothing = RoutineUpdate(added: [], updated: 0, newer: 0)

    private static func hevys(_ id: String, _ title: String, folder: Int? = 1, kilograms: Double = 80, sets: Int = 3,
                              supersets: [Double?] = [nil]) -> HevyRoutine {
        HevyRoutine(id: id, title: title, folderID: folder, updatedAt: "\(title)\(kilograms)\(sets)", exercises: supersets.enumerated().map {
            HevyRoutineExercise(title: "Press", exerciseTemplateID: "press-\($0.offset)", supersetID: $0.element, restSeconds: 90,
                                sets: Array(repeating: HevyRoutineSet(type: .normal, weightKg: kilograms, reps: 8), count: sets))
        })
    }

    private static func hevy(_ routines: [HevyRoutine], folders: [Int] = [1, 2]) -> HevyRoutineLibrary {
        HevyRoutineLibrary(routines: routines, folders: folders.map { .init(id: $0, index: Double($0), title: "Folder \($0)") }, fetchedAt: at)
    }

    /// Push and Legs, both in folder 1.
    private static let first = KeptRoutineLibrary.empty.taking(hevy([hevys("push", "Push"), hevys("legs", "Legs")]), own: []).library

    /// The player's own Push, with one more set.
    private static func mine(_ sets: Int = 4, title: String = "Push") -> RoutineDocument {
        OwnRoutineAdapter.document(hevys("push", title, sets: sets), at: at).ownVersion(id: "ir-push", at: at)
    }

    private static func row(_ id: String, in library: KeptRoutineLibrary) throws -> KeptRoutineLibrary.Routine {
        try #require(library.routines.first { $0.id == id })
    }

    private static func listed(_ library: KeptRoutineLibrary, own: [RoutineDocument] = []) -> [String] {
        library.library(own: own.map(OwnRoutineAdapter.routine), documents: own).folders
            .map { "\($0.title): \($0.routines.map { $0.id ?? "" }.joined(separator: " "))" }
    }

    @Test("New in Hevy: added, in its folder")
    func newInHevyIsAdded() {
        let (library, update) = Self.first.taking(
            Self.hevy([Self.hevys("push", "Push"), Self.hevys("legs", "Legs"), Self.hevys("pull", "Pull", folder: 2)]), own: [])
        #expect(update == RoutineUpdate(added: ["pull"], updated: 0, newer: 0))
        #expect(Self.listed(library) == ["Folder 1: push legs", "Folder 2: pull"])
        #expect(library.takenAt == Self.at)
    }

    @Test("Changed in Hevy and not here: updated")
    func changedOnlyInHevyIsUpdated() throws {
        let (library, update) = Self.first.taking(Self.hevy([Self.hevys("push", "Push B"), Self.hevys("legs", "Legs")]), own: [])
        #expect(try Self.row("push", in: library).taken.title == "Push B")
        #expect(update == RoutineUpdate(added: [], updated: 1, newer: 0))
    }

    @Test("A weight alone is taken without a word")
    func aWeightAloneIsTakenQuietly() throws {
        let (library, update) = Self.first.taking(Self.hevy([Self.hevys("push", "Push", kilograms: 85), Self.hevys("legs", "Legs")]), own: [])
        #expect(try Self.row("push", in: library).taken.exercises?[0].sets?[0].weightKg == 85)
        #expect(update == Self.nothing)
    }

    @Test("Changed here and not in Hevy: yours stays")
    func changedOnlyHereStays() throws {
        let (library, update) = Self.first.taking(Self.hevy([Self.hevys("push", "Push"), Self.hevys("legs", "Legs")]), own: [Self.mine()])
        #expect(try Self.row("push", in: library).sent == nil)
        #expect(update == Self.nothing)
        #expect(Self.listed(library, own: [Self.mine()]) == ["Folder 1: ir-push legs"])
    }

    @Test("Changed in both: yours stays, and Hevy's is offered once")
    func changedInBothIsOffered() throws {
        let hevy = Self.hevy([Self.hevys("push", "Push B"), Self.hevys("legs", "Legs")])
        let (library, update) = Self.first.taking(hevy, own: [Self.mine()])
        let row = try Self.row("push", in: library)
        #expect(row.taken.title == "Push" && row.sent?.title == "Push B")
        #expect(update == RoutineUpdate(added: [], updated: 0, newer: 1))
        let again = library.taking(hevy, own: [Self.mine()])
        #expect(again.update == Self.nothing && again.library == library)
    }

    @Test("The same change made in both is not offered")
    func theSameChangeInBothIsNotOffered() throws {
        let (library, update) = Self.first.taking(Self.hevy([Self.hevys("push", "Push", kilograms: 90, sets: 4), Self.hevys("legs", "Legs")]),
                                                  own: [Self.mine(4)])
        let row = try Self.row("push", in: library)
        #expect(row.sent == nil && row.taken.exercises?[0].sets?.count == 4)
        #expect(update == Self.nothing)
    }

    @Test("Deleted in Hevy, or its folder deleted: it stays here, where it was")
    func deletedInHevyStays() {
        let (library, update) = Self.first.taking(Self.hevy([Self.hevys("legs", "Legs", folder: 2)], folders: [2]), own: [])
        #expect(Self.listed(library) == ["Folder 2: legs", "Folder 1: push"])
        #expect(update == RoutineUpdate(added: [], updated: 1, newer: 0))
    }

    @Test("Deleted here: it does not come back, even if Hevy's changes")
    func deletedHereStaysAway() throws {
        var kept = Self.first
        let index = try #require(kept.routines.firstIndex { $0.id == "push" })
        kept.routines[index].deletedAt = Self.at
        let (library, update) = kept.taking(Self.hevy([Self.hevys("push", "Push B", folder: 2), Self.hevys("legs", "Legs")]), own: [])
        #expect(try Self.row("push", in: library) == kept.routines[index])
        #expect(update == Self.nothing)
        #expect(Self.listed(library) == ["Folder 1: legs"])
    }

    @Test("An empty answer from Hevy removes nothing")
    func anEmptyReadingRemovesNothing() {
        let (library, update) = Self.first.taking(Self.hevy([], folders: []), own: [])
        #expect(Self.listed(library) == ["Folder 1: push legs"])
        #expect(update == Self.nothing)
    }

    @Test("Moved in Hevy and not here: moves")
    func movedInHevyMoves() throws {
        let (library, update) = Self.first.taking(Self.hevy([Self.hevys("push", "Push", folder: 2), Self.hevys("legs", "Legs")]), own: [])
        #expect(try Self.row("push", in: library).folderID == 2)
        #expect(update == RoutineUpdate(added: [], updated: 1, newer: 0))
    }

    @Test("Moved here: it stays where the player put it, whatever Hevy does")
    func movedHereStays() {
        var kept = Self.first
        kept.folders.append(.init(id: -1, title: "Winter block", position: 9))
        kept.places = ["push": -1, "legs": nil]
        let (library, update) = kept.taking(Self.hevy([Self.hevys("push", "Push", folder: 2), Self.hevys("legs", "Legs", folder: 2)]), own: [])
        #expect(Self.listed(library) == ["Winter block: push", "No folder: legs"])
        #expect(update == Self.nothing)
    }

    @Test("Supersets are compared by which exercises share one, not by Hevy's numbers for them")
    func supersetsAreComparedByWhoSharesOne() {
        func pairs(_ ids: [Double?]) -> RoutineContents { RoutineContents(Self.hevys("push", "Push", supersets: ids)) }
        #expect(pairs([0, 0, 1, 1]) == pairs([3, 3, 7, 7]))
        #expect(pairs([0, 0, 1, 1]) != pairs([0, 1, 1, 0]))
        #expect(pairs([nil, nil, 4]) == pairs([nil, nil, nil]))
    }

    @Test("A folder with nothing in it is not listed, and the player's own come first in theirs")
    func aFolderWithNothingInItIsNotListed() {
        let made = RoutineDocument(id: "ir-made", title: "Made", createdAt: Self.at, exercises: [])
        let placed = RoutineDocument(id: "ir-placed", title: "Placed", createdAt: Self.at, exercises: [])
        var library = Self.first
        library.places = ["ir-placed": 1]
        #expect(Self.listed(library, own: [made, placed]) == ["Folder 1: ir-placed push legs", "No folder: ir-made"])
    }

    @Test("Every name a routine has gone by leads to the one that stands now")
    func everyNameLeadsToTheOneThatStands() throws {
        var library = Self.first
        library.versions = ["push": ["ir-older", "ir-push"], "gone": ["ir-lost"]]
        let lost = RoutineDocument(id: "ir-lost", sourceRoutineID: "gone", title: "Lost", createdAt: Self.at, exercises: [])
        let mine = library.standing(own: [Self.mine(), lost])
        #expect(mine["push"] == "ir-push" && mine["ir-older"] == "ir-push" && mine["ir-push"] == "ir-push")
        #expect(mine["gone"] == "ir-lost" && mine["ir-lost"] == "ir-lost" && mine["legs"] == "legs")
        #expect(library.standing(own: [])["ir-push"] == "push")
        library.routines[0].deletedAt = Self.at
        #expect(library.standing(own: [])["push"] == nil && library.standing(own: [])["ir-push"] == nil)
    }
}
