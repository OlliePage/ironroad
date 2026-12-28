import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// The routines Ironroad keeps, across a refresh, a deletion, a move and an
/// answer to Hevy's newer version.
struct SQLiteRoutineLibraryTests {
    private static let at = Date(timeIntervalSince1970: 1_798_000_000.123)

    private struct World {
        let database: IronroadDatabase
        let store: SQLiteOwnRoutineStore

        /// Push and Legs, both in folder 1, already taken.
        init(taking routines: [HevyRoutine]? = [hevys("push"), hevys("legs")]) async throws {
            database = try .inMemory()
            try await SQLiteAccountStore(database: database).prepareOwner(readKey: "the owner's read key", at: at)
            store = SQLiteOwnRoutineStore(database: database)
            if let routines { _ = try await take(routines) }
        }

        @discardableResult
        func take(_ routines: [HevyRoutine], for user: UserID = .owner) async throws -> RoutineUpdate {
            try await store.take(HevyRoutineLibrary(routines: routines, folders: [.init(id: 1, index: 0, title: "Split")], fetchedAt: at), for: user)
        }
        /// The player's own version of one of Hevy's.
        func change(_ id: String, id own: String = RoutineDocument.newID(), base: Int = 0) async throws -> OwnRoutineSaving {
            var mine = OwnRoutineAdapter.document(hevys(id), at: at).ownVersion(id: own, at: at)
            mine.title = "Mine"
            return try await store.save(mine, baseRevision: base, at: at, for: .owner)
        }
        func kept() async throws -> KeptRoutineLibrary { try await store.library(for: .owner) }
        func row(_ id: String) async throws -> KeptRoutineLibrary.Routine { try #require(try await kept().routines.first { $0.id == id }) }
        /// "Split: push legs"
        func listed(for user: UserID = .owner) async throws -> [String] {
            let own = try await store.live(for: user)
            return try await store.library(for: user).library(own: own.map(OwnRoutineAdapter.routine), documents: own).folders
                .map { "\($0.title): \($0.routines.map { $0.title ?? "" }.joined(separator: " "))" }
        }
        func delete(_ id: String) async throws { #expect(try await store.delete(id: id, andHevys: true, at: at.addingTimeInterval(60), for: .owner)) }
    }

    private static func hevys(_ id: String, title: String? = nil, revision: String = "one") -> HevyRoutine {
        HevyRoutine(id: id, title: title ?? id, folderID: 1, updatedAt: revision, exercises: [
            HevyRoutineExercise(title: "Bench", exerciseTemplateID: "BENCH", restSeconds: 90,
                                sets: [HevyRoutineSet(type: .normal, weightKg: 80, reps: 8)]),
        ])
    }

    private static func saved(_ saving: OwnRoutineSaving?) throws -> RoutineDocument {
        guard case .saved(let document) = saving else { throw RoutineDocumentError.invalid("\(String(describing: saving))") }
        return document
    }

    @Test("Taking the same again changes nothing, and what was kept comes back whole")
    func takingTwiceChangesNothingMore() async throws {
        let world = try await World(taking: nil)
        #expect(try await world.kept() == .empty)
        #expect(try await world.take([Self.hevys("push"), Self.hevys("legs")]) == RoutineUpdate(added: ["push", "legs"], updated: 0, newer: 0))
        let first = try await world.kept()
        #expect(first.takenAt == Self.at && first.routines.map(\.taken) == [Self.hevys("push"), Self.hevys("legs")])
        #expect(try await world.take([Self.hevys("push"), Self.hevys("legs")]) == RoutineUpdate(added: [], updated: 0, newer: 0))
        #expect(try await world.kept() == first)
    }

    @Test("One of Hevy's that is deleted stays away until it is brought back")
    func deletingOneOfHevysKeepsItAway() async throws {
        let world = try await World()
        try await world.delete("push")
        try await world.take([Self.hevys("push", title: "New", revision: "two"), Self.hevys("legs")])
        #expect(try await world.listed() == ["Split: legs"])
        #expect(try Self.saved(try await world.store.restore(id: "push", for: .owner)).title == "push")
        #expect(try await world.listed() == ["Split: push legs"])
    }

    @Test("Deleting the player's version deletes Hevy's under it, and bringing it back brings both", arguments: [true, false])
    func deletingAnOwnVersionTakesHevysWithIt(byItsOwnID: Bool) async throws {
        let world = try await World()
        let own = try Self.saved(try await world.change("push"))
        let id = byItsOwnID ? own.id : "push"
        try await world.delete(id)
        #expect(try await world.listed() == ["Split: legs"])
        #expect(try await world.store.restore(id: id, for: .owner) == .saved(own))
        #expect(try await world.listed() == ["Split: Mine legs"])
    }

    @Test("Deleting again a version that is already gone leaves Hevy's alone")
    func deletingAgainLeavesHevys() async throws {
        let world = try await World()
        let own = try Self.saved(try await world.change("push"))
        try await world.take([Self.hevys("push", title: "New", revision: "two"), Self.hevys("legs")])
        #expect(try await world.store.answer(id: own.id, takesHevys: true, revision: "two", at: Self.at, for: .owner))
        try await world.delete(own.id)
        #expect(try await world.listed() == ["Split: New legs"])
    }

    @Test("A change sent late, for a routine deleted on another device, does not bring it back")
    func aLateChangeDoesNotBringItBack() async throws {
        let world = try await World()
        try await world.delete("push")
        #expect(try await world.change("push") == .gone)
        #expect(try await world.listed() == ["Split: legs"])
    }

    @Test("Taking Hevy's version, and undoing that")
    func takingHevysAndUndoingIt() async throws {
        let world = try await World()
        let own = try Self.saved(try await world.change("push"))
        try await world.take([Self.hevys("push", title: "New", revision: "two"), Self.hevys("legs")])
        #expect(try await world.listed() == ["Split: Mine legs"])
        // The answer to the first was lost, and it is sent again.
        for _ in 0..<2 { #expect(try await world.store.answer(id: own.id, takesHevys: true, revision: "two", at: Self.at, for: .owner)) }
        #expect(try await world.listed() == ["Split: New legs"])
        #expect(try await world.store.restore(id: own.id, for: .owner) == .saved(own))
        #expect(try await world.listed() == ["Split: Mine legs"])
        #expect(try await world.row("push").sent == nil)
    }

    @Test("Keeping the player's own is not asked again until Hevy's changes again")
    func keepingMineIsNotAskedTwice() async throws {
        let world = try await World()
        let own = try Self.saved(try await world.change("push"))
        let newer = [Self.hevys("push", title: "New", revision: "two"), Self.hevys("legs")]
        #expect(try await world.take(newer).newer == 1)
        #expect(try await world.store.answer(id: own.id, takesHevys: false, revision: "two", at: Self.at, for: .owner))
        #expect(try await world.take(newer) == RoutineUpdate(added: [], updated: 0, newer: 0))
        #expect(try await world.row("push").sent == nil)
        #expect(try await world.listed() == ["Split: Mine legs"])
        #expect(try await world.take([Self.hevys("push", title: "Newest", revision: "three"), Self.hevys("legs")]).newer == 1)
    }

    @Test("An answer to a version that is no longer the newest is refused")
    func anAnswerToAnOlderVersionIsRefused() async throws {
        let world = try await World()
        let own = try Self.saved(try await world.change("push"))
        try await world.take([Self.hevys("push", title: "New", revision: "two"), Self.hevys("legs")])
        let before = try await world.kept()
        #expect(try await world.store.answer(id: own.id, takesHevys: true, revision: "one", at: Self.at, for: .owner) == false)
        #expect(try await world.store.answer(id: "nobody", takesHevys: true, revision: "two", at: Self.at, for: .owner) == false)
        #expect(try await world.kept() == before)
        #expect(try await world.listed() == ["Split: Mine legs"])
    }

    @Test("A routine goes to a folder, a new one or none, and stays there under any of its names")
    func moving() async throws {
        let world = try await World()
        let owner = UserID.owner
        #expect(try await world.store.move(id: "push", to: .new(" Winter block "), for: owner)
            == .moved(RoutineFolder(folderID: -1, title: "Winter block", count: 1)))
        let own = try Self.saved(try await world.change("push"))
        #expect(try await world.listed() == ["Split: legs", "Winter block: Mine"])
        #expect(try await world.store.move(id: "legs", to: .folder(-1), for: owner)
            == .moved(RoutineFolder(folderID: -1, title: "Winter block", count: 2)))
        #expect(try await world.store.move(id: own.id, to: .none, for: owner) == .moved(nil))
        try await world.take([Self.hevys("push"), Self.hevys("legs")])
        #expect(try await world.listed() == ["Winter block: legs", "No folder: Mine"])
        #expect(try await world.store.move(id: "nobody", to: .none, for: owner) == .noRoutine)
        #expect(try await world.store.move(id: "starter-push", to: .none, for: owner) == .noRoutine)
        #expect(try await world.store.move(id: "legs", to: .folder(9), for: owner) == .noFolder)
        for title in ["  ", String(repeating: "x", count: 61), "a\u{0}b"] {
            #expect(try await world.store.move(id: "legs", to: .new(title), for: owner) == .badTitle)
        }
    }

    @Test("A folder of a name that is there already is that folder")
    func aFolderOfTheSameNameIsTheSameFolder() async throws {
        let world = try await World()
        _ = try await world.store.move(id: "push", to: .new("Winter block"), for: .owner)
        #expect(try await world.store.move(id: "legs", to: .new("winter Block"), for: .owner)
            == .moved(RoutineFolder(folderID: -1, title: "Winter block", count: 2)))
        #expect(try await world.kept().folders.map(\.id) == [1, -1])
        _ = try await world.store.move(id: "legs", to: .new("Travel"), for: .owner)
        #expect(try await world.kept().folders.map(\.id) == [1, -1, -2])
    }

    @Test("A player who has never read Hevy can have folders too")
    func foldersWithoutHevy() async throws {
        let world = try await World(taking: nil)
        let made = RoutineDocument(id: RoutineDocument.newID(), title: "Made", createdAt: Self.at, exercises: [])
        _ = try await world.store.save(made, baseRevision: 0, at: Self.at, for: .owner)
        _ = try await world.store.move(id: made.id, to: .new("Mine"), for: .owner)
        #expect(try await world.listed() == ["Mine: Made"])
        #expect(try await world.kept().takenAt == nil)
    }

    @Test("Only routines made here count towards the most there may be")
    func onlyRoutinesMadeHereCountToTheLimit() async throws {
        let world = try await World(taking: (0..<100).map { Self.hevys("hevy-\($0)") })
        func make() async throws -> OwnRoutineSaving {
            try await world.store.save(RoutineDocument(id: RoutineDocument.newID(), title: "Made", createdAt: Self.at, exercises: []),
                                       baseRevision: 0, at: Self.at, for: .owner)
        }
        for _ in 0..<99 { _ = try await make() }
        _ = try Self.saved(try await world.change("hevy-0"))
        _ = try Self.saved(try await make())
        #expect(try await make() == .tooMany)
        _ = try Self.saved(try await world.change("hevy-1"))
    }

    @Test("One player's library is theirs alone")
    func onePlayersLibraryIsTheirsAlone() async throws {
        let world = try await World()
        try await world.database.writer.write {
            try $0.execute(sql: "INSERT INTO account (user_id, local_tag, joined_at) VALUES ('friend', ?, 1)",
                           arguments: [String(repeating: "f", count: 64)])
        }
        let friend = try UserID("friend")
        #expect(try await world.store.library(for: friend) == .empty)
        #expect(try await world.store.delete(id: "push", andHevys: true, at: Self.at, for: friend) == false)
        #expect(try await world.store.move(id: "push", to: .none, for: friend) == .noRoutine)
        try await world.take([Self.hevys("push", title: "Theirs")], for: friend)
        #expect(try await world.listed() == ["Split: push legs"])
        #expect(try await world.listed(for: friend) == ["Split: Theirs"])
    }
}
